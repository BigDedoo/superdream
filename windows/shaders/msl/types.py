"""The MSL type system: value types, Metal's memory layout and GLSL spellings.

Every type has two GLSL forms. The value form is what expressions and locals
use. The memory form is what sits behind a buffer address: bool is a byte,
float3 occupies 16 bytes, and structs carry explicit padding so that GLSL's
scalar block layout reproduces Metal's offsets exactly.
"""
import zlib


class CompileError(Exception):
    def __init__(self, message, where=None):
        super().__init__(message)
        self.message, self.where = message, where

    def __str__(self):
        return f"{self.where[0]}:{self.where[1]}: error: {self.message}" if self.where else f"error: {self.message}"


SCALARS = {
    # name: (size, glsl scalar, glsl vector prefix, rank, class)
    "bool": (1, "bool", "bvec", 0, "b"),
    "char": (1, "int8_t", "i8vec", 1, "i"),
    "uchar": (1, "uint8_t", "u8vec", 1, "u"),
    "short": (2, "int16_t", "i16vec", 2, "i"),
    "ushort": (2, "uint16_t", "u16vec", 2, "u"),
    "int": (4, "int", "ivec", 3, "i"),
    "uint": (4, "uint", "uvec", 3, "u"),
    "long": (8, "int64_t", "i64vec", 4, "i"),
    "ulong": (8, "uint64_t", "u64vec", 4, "u"),
    "half": (2, "float16_t", "f16vec", 5, "f"),
    "float": (4, "float", "vec", 6, "f"),
}


def up(n, a):
    return (n + a - 1) // a * a


class Type:
    kind = "?"
    def __repr__(self):
        return self.name


class Void(Type):
    kind, name, glsl = "void", "void", "void"


class NullPtr(Type):
    kind, name = "nullptr", "nullptr_t"


class InitList(Type):
    kind, name = "init", "<initializer list>"


class Scalar(Type):
    kind = "scalar"
    def __init__(self, name):
        self.name = name
        self.size, self.glsl, self.prefix, self.rank, self.cls = SCALARS[name]
        self.align = self.size
        self.elem, self.n = self, 1


class Vec(Type):
    kind = "vec"
    def __init__(self, elem, n, packed):
        self.elem, self.n, self.packed = elem, n, packed
        self.name = ("packed_" if packed else "") + elem.name + str(n)
        self.size = elem.size * (n if packed or n != 3 else 4)
        self.align = elem.size if packed else self.size
        self.glsl = elem.prefix + str(n)


class Mat(Type):
    kind = "mat"
    def __init__(self, elem, cols, rows):
        self.elem, self.cols, self.rows = elem, cols, rows
        self.name = f"{elem.name}{cols}x{rows}"
        self.col = vec(elem, rows)
        self.size, self.align = self.col.size * cols, self.col.align
        self.glsl = ("f16" if elem.name == "half" else "") + f"mat{cols}x{rows}"


class Array(Type):
    kind = "array"
    def __init__(self, elem, n):
        self.elem, self.n = elem, n
        self.name = f"{elem.name}[{n}]"

    size = property(lambda s: s.elem.size * s.n)
    align = property(lambda s: s.elem.align)


class Enum(Type):
    """An enumeration behaves as its underlying integer, but takes part in overloading as itself."""
    kind = "enum"
    def __init__(self, name, base):
        self.name, self.base = name, base
        self.size, self.align, self.glsl = base.size, base.align, base.glsl


class Field:
    def __init__(self, name, type, attrs, where, init=None):
        self.name, self.type, self.attrs, self.where, self.init = name, type, attrs, where, init


class Struct(Type):
    kind = "struct"
    def __init__(self, name, fields, uid):
        self.name, self.fields, self.uid = name, fields, uid
        self.index = {f.name: f for f in fields}
        self.glsl = f"S{uid}_{name.split('::')[-1]}"
        self.resources = bool(fields) and all(f.type.kind in ("texture", "sampler") for f in fields)
        self.offsets, self.size, self.align = {}, 0, 1
        if self.resources:
            return
        at = 0
        for f in fields:
            if f.type.kind in ("texture", "sampler", "pointer"):
                raise CompileError(f"unsupported member type {f.type} in struct {name}", f.where)
            at = up(at, f.type.align)
            self.offsets[f.name] = at
            at += f.type.size
            self.align = max(self.align, f.type.align)
        self.size = max(1, up(at, self.align))


class Pointer(Type):
    kind = "pointer"
    size = align = 8
    def __init__(self, to, space):
        self.to, self.space = to, space
        self.name = f"{space} {to.name}*"


class Atomic(Type):
    kind = "atomic"
    def __init__(self, base):
        self.base, self.name, self.size, self.align = base, f"atomic_{base.name}", base.size, base.align


class Texture(Type):
    kind = "texture"
    SHAPES = {"1d": ("1D", 1), "2d": ("2D", 2), "2d_array": ("2DArray", 2), "3d": ("3D", 3), "cube": ("Cube", 3),
              "cube_array": ("CubeArray", 3), "2d_ms": ("2DMS", 2)}
    def __init__(self, shape, elem, access, depth):
        self.shape, self.elem, self.access, self.depth = shape, elem, access, depth
        self.name = ("depth" if depth else "texture") + f"{shape}<{elem.name},{access}>"
        self.storage = access in ("write", "read_write")
        prefix = {"i": "i", "u": "u"}.get(elem.cls, "")
        self.suffix, self.coords = self.SHAPES[shape]
        self.arrayed = shape.endswith("_array")
        # texels always arrive in 32-bit vectors and are converted after the fetch
        self.texel = vec(SCALAR["int" if prefix == "i" else "uint" if prefix == "u" else "float"], 4)
        self.glsl = ("writeonly " if access == "write" else "") + prefix + ("image" if self.storage else "texture") + self.suffix
        self.dim = ("depth" if depth else "") + shape

    @property
    def sampler(self):
        return self.glsl.replace("texture", "sampler")


class Sampler(Type):
    kind, name = "sampler", "sampler"


class Param(Type):
    """A template type parameter while the arguments of a call are being deduced."""
    kind = "param"
    size = align = 1
    def __init__(self, name):
        self.name = name


class Function(Type):
    kind, name = "lambda", "<lambda>"


_cache = {}


def _intern(cls, *key):
    full = (cls, *((id(k) if isinstance(k, Type) else k) for k in key))
    if full not in _cache:
        _cache[full] = cls(*key)
    return _cache[full]


SCALAR = {n: Scalar(n) for n in SCALARS}
BOOL, INT, UINT, FLOAT, HALF, ULONG, LONG = (SCALAR[n] for n in ("bool", "int", "uint", "float", "half", "ulong", "long"))
VOID, NULLPTR, INIT, SAMPLER, LAMBDA = Void(), NullPtr(), InitList(), Sampler(), Function()


def vec(elem, n, packed=False):
    return elem if n == 1 else _intern(Vec, elem, n, packed)


def mat(elem, c, r): return _intern(Mat, elem, c, r)
def array(elem, n): return _intern(Array, elem, n)
def pointer(to, space): return _intern(Pointer, to, space)
def atomic(base): return _intern(Atomic, base)
def texture(shape, elem, access, depth): return _intern(Texture, shape, elem, access, depth)


_structs = {}


def struct(name, fields):
    """Structs from a shared header are one type in every file that includes it."""
    key = (name, tuple((f.name, id(f.type), repr(f.attrs)) for f in fields))
    if key not in _structs:
        text = name + "".join(f"|{f.name}:{f.type.name}#{getattr(f.type, 'uid', '')}{f.attrs}" for f in fields)
        _structs[key] = Struct(name, fields, f"{zlib.crc32(text.encode()):08x}")
    return _structs[key]


def builtin_types():
    names = {"void": VOID, "size_t": ULONG, "ptrdiff_t": LONG, "sampler": SAMPLER,
             "atomic_uint": atomic(UINT), "atomic_int": atomic(INT)}
    for n, s in SCALAR.items():
        names[n] = s
        for k in (2, 3, 4):
            names[f"{n}{k}"] = vec(s, k)
            names[f"packed_{n}{k}"] = vec(s, k, True)
    for n in ("float", "half"):
        for c in (2, 3, 4):
            for r in (2, 3, 4):
                names[f"{n}{c}x{r}"] = mat(SCALAR[n], c, r)
    for bits, name in ((8, "char"), (16, "short"), (32, "int"), (64, "long")):
        names[f"int{bits}_t"], names[f"uint{bits}_t"] = SCALAR[name], SCALAR["u" + name]
    return names


def unpacked(t):
    return vec(t.elem, t.n) if t.kind == "vec" and t.packed else t


def plain(t):
    """What an expression of this type computes with: packing and enumerations are gone."""
    return t.base if t.kind == "enum" else unpacked(t)


def is_num(t):
    return t.kind in ("scalar", "vec", "enum")


def same_memory(t):
    """True when a memory lvalue of this type can be used as a value without conversion."""
    if t.kind in ("scalar", "enum"):
        return t is not BOOL
    if t.kind == "vec":
        return t.elem is not BOOL and (t.packed or t.n != 3)
    if t.kind == "mat":
        return t.rows != 3
    return t.kind == "atomic"


def memory_glsl(t):
    """GLSL type and array suffix of the memory form. Structs need Names.memory()."""
    if t is BOOL:
        return "uint8_t"
    if t.kind == "vec":
        e = SCALAR["uchar"] if t.elem is BOOL else t.elem
        return e.prefix + str(4 if t.n == 3 and not t.packed else t.n)
    if t.kind == "mat":
        return mat(t.elem, t.cols, 4 if t.rows == 3 else t.rows).glsl
    if t.kind == "atomic":
        return t.base.glsl
    if t.kind == "struct":
        return "M" + t.glsl
    return t.glsl
