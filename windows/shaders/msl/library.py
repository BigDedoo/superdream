"""The parts of metal_stdlib the shaders use, expressed in GLSL.

Where GLSL leaves a case undefined that Metal defines (NaN in min/max/clamp,
fmod and % on negative numbers, round, reversed smoothstep edges), a small
helper function spells out Metal's behaviour.
"""
import zlib
from .types import *
from .values import *
from .parser import Node

# {T} type, {S} its scalar, {B} matching bool vector. Keys may depend on other helpers.
HELPERS = {
    # NMin/NMax/NClamp return the operand that is a number, as C's fmin and Apple's GPUs do. FMin leaves NaN undefined.
    "nmin": ([], 'spirv_instruction(set = "GLSL.std.450", id = 79) {T} nmin({T} a, {T} b);'),
    "nmax": ([], 'spirv_instruction(set = "GLSL.std.450", id = 80) {T} nmax({T} a, {T} b);'),
    "nclamp": ([], 'spirv_instruction(set = "GLSL.std.450", id = 81) {T} nclamp({T} x, {T} a, {T} b);'),
    "h_fmod": ([], "{T} h_fmod({T} x, {T} y) {{ return x - y * trunc(x / y); }}"),
    "h_round": ([], "{T} h_round({T} x) {{ {T} t = trunc(x); return t + sign(x) * step({T}(0.5), abs(x - t)); }}"),
    "h_smoothstep": (["nclamp"], "{T} h_smoothstep({T} a, {T} b, {T} x) {{ {T} t = nclamp((x - a) / (b - a), {T}(0.0), {T}(1.0)); return t * t * ({T}(3.0) - {T}(2.0) * t); }}"),
    "crem": ([], "{T} crem({T} a, {T} b) {{ return a - b * (a / b); }}"),
    "h_copysign": ([], "{T} h_copysign({T} x, {T} y) {{ return mix(abs(x), -abs(x), lessThan({T2}(y), {T2}(0.0))); }}"),
    "h_demote": ([], "void h_demote() {{ demote; }}"),
    "h_atan2": ([], "{T} h_atan2({T} y, {T} x) {{ return atan(y, x); }}"),
}


def helper(em, name, t=None):
    deps, text = HELPERS[name]
    for d in deps: helper(em, d, t)
    em.code.use("helper", (name, t.name if t else ""), text.format(T=t.glsl if t else "", T2=t.glsl if t else ""))
    return name


def unify(em, vals, floats=True):
    """One type for all arguments of a component-wise function, like overload resolution in metal_stdlib."""
    types = [plain(v.type) for v in vals]
    vectors = [t for t in types if t.kind == "vec"]
    if any(t.kind not in ("vec", "scalar") for t in types):
        em.fail(f"no matching library function for arguments ({', '.join(v.type.name for v in vals)})")
    if vectors:
        t = vectors[0]
        if any(x is not t for x in vectors) or floats and t.elem.cls != "f":
            em.fail(f"no matching library function for arguments ({', '.join(v.type.name for v in vals)})")
    else:
        t = types[0] if len(types) == 1 and types[0].cls == "f" else arithmetic(types[0], types[0])
        for x in types[1:]: t = arithmetic(t, x)
        if floats and t.cls != "f": t = FLOAT
    return t, [em.convert(v, t) for v in vals]


def out(code, t, vals, cexpr=False):
    return Val(code, t, pure=all(v.pure for v in vals), cexpr=cexpr)


def simple(glsl, count=1, floats=True, scalar=False):
    """A GLSL function with the same meaning; scalar: vectors in, a number out."""
    def f(em, a):
        if len(a) != count: em.fail(f"wrong number of arguments to {glsl}")
        t, a = unify(em, a, floats)
        return out(f"{glsl}({', '.join(v.code for v in a)})", t.elem if scalar else t, a)
    return f


def helped(name, count):
    def f(em, a):
        if len(a) != count: em.fail(f"wrong number of arguments to {name}")
        t, a = unify(em, a)
        return out(f"{helper(em, name, t)}({', '.join(v.code for v in a)})", t, a)
    return f


def extremum(glsl, name, count=2):
    def f(em, a):
        if len(a) != count: em.fail(f"wrong number of arguments to {glsl}")
        t, a = unify(em, a, False)
        fn = helper(em, name, t) if t.elem.cls == "f" else glsl
        if count == 3 and glsl != "clamp": return out(f"{fn}({a[0].code}, {fn}({a[1].code}, {a[2].code}))", t, a)
        return out(f"{fn}({', '.join(v.code for v in a)})", t, a)
    return f


def saturate(em, a):
    t, a = unify(em, a)
    return out(f"{helper(em, 'nclamp', t)}({a[0].code}, {t.glsl}(0.0), {t.glsl}(1.0))", t, a)


def absolute(em, a):
    t, a = unify(em, a, False)
    return out(a[0].code if t.elem.cls == "u" else f"abs({a[0].code})", t, a)


def squared(two):
    def f(em, a):
        t, a = unify(em, a)
        x = f"({a[0].code} - {a[1].code})" if two else a[0].code
        if not all(v.pure for v in a): em.fail("squared lengths of expressions with side effects are not supported")
        return out(f"dot({x}, {x})", t.elem, a)
    return f


def select(em, a):
    """select(a, b, c): b where c is true."""
    c = em.value(a[2])
    t, v = unify(em, a[:2], False)
    if c.type.kind == "scalar" and t.kind == "vec": em.fail("select() needs a condition per component")
    cond = em.convert(c, vec(BOOL, t.n), True)
    return out(f"mix({v[0].code}, {v[1].code}, {cond.code})" if t.n > 1 else f"({cond.code} ? {v[1].code} : {v[0].code})", t, [*v, c])


def reduce(name):
    def f(em, a):
        t = plain(a[0].type)
        v = em.convert(a[0], vec(BOOL, t.n), True)
        return out(f"{name}({v.code})" if t.n > 1 else v.code, BOOL, a)
    return f


def classify(name):
    def f(em, a):
        t, a = unify(em, a)
        code = f"{name}({a[0].code})"
        if name == "isfinite":
            code = f"lessThan(abs({a[0].code}), {t.glsl}(uintBitsToFloat(0x7f800000u)))" if t.n > 1 else f"(abs({a[0].code}) < {t.glsl}(uintBitsToFloat(0x7f800000u)))"
        return out(code, vec(BOOL, t.n), a)
    return f


def derivative(name):
    def f(em, a):
        if em.stage != "fragment": em.fail(f"{name} is only available in fragment functions")
        t, a = unify(em, a)
        wide = em.convert(a[0], vec(FLOAT, t.n), True)
        return em.convert(Val(f"{name}({wide.code})", wide.type, pure=wide.pure), t, True)
    return f


def refract(em, a):
    t, v = unify(em, a[:2])
    eta = em.convert(a[2], t.elem)
    return out(f"refract({v[0].code}, {v[1].code}, {eta.code})", t, [*v, eta])


def matrix(name):
    def f(em, a):
        v = em.value(a[0])
        if v.type.kind != "mat": em.fail(f"{name} needs a matrix")
        t = mat(v.type.elem, v.type.rows, v.type.cols) if name == "transpose" else v.type.elem
        return out(f"{name}({v.code})", t, a)
    return f


def discard(em, a):
    if em.stage != "fragment": em.fail("discard_fragment is only available in fragment functions")
    return Val(f"{helper(em, 'h_demote')}()", VOID, pure=False)


def defined(em, a):
    if not a[0].code.startswith("fc"): em.fail("is_function_constant_defined needs a function constant")
    return Val(a[0].code + "_set", BOOL, cexpr=True)


def subgroup(name):
    def f(em, a):
        if em.stage != "kernel": em.fail("SIMD-group functions are only supported in kernels")
        em.code.use("feature", "subgroup")
        return Val(f"{name}({em.convert(a[0], BOOL, True).code})", BOOL, pure=False)
    return f


def atomic_call(glsl):
    def f(em, a):
        p = a[0]
        if p.type.kind != "pointer" or p.type.to.kind != "atomic": em.fail("expected a pointer to an atomic")
        base = p.type.to.base
        target = em.deref(p)
        if glsl == "load": return Val(f"atomicAdd({target.code}, {literal(0, base).code})", base, pure=False)
        v = em.convert(a[1], base)
        if glsl == "store": return Val(f"atomicExchange({target.code}, {v.code})", VOID, pure=False)
        if glsl == "sub": return Val(f"atomicAdd({target.code}, -{v.code})", base, pure=False)
        return Val(f"{glsl}({target.code}, {v.code})", base, pure=False)
    return f


def bits(glsl):
    def f(em, a):
        t, a = unify(em, a, False)
        if t.elem.cls == "f" or t.elem.size != 4: em.fail(f"unsupported operand of {glsl}")
        u = vec(UINT, t.n)
        x = em.convert(a[0], u, True).code
        code = {"clz": f"(31 - findMSB({x}))", "ctz": f"bitfieldExtract(findLSB({x}), 0, 6)"}.get(glsl, f"{glsl}({x})")
        if glsl == "ctz": code = f"findLSB({x})"
        return out(f"{t.glsl}({code})", t, a)
    return f


FUNCTIONS = {
    **{n: simple(n) for n in ("sign", "floor", "ceil", "trunc", "fract", "sqrt", "exp", "exp2", "log", "log2", "sin", "cos", "tan",
                              "asin", "acos", "atan", "sinh", "cosh", "tanh", "normalize")},
    "rsqrt": simple("inversesqrt"), "rint": simple("roundEven"), "round": helped("h_round", 1),
    "atan2": simple("atan", 2), "pow": simple("pow", 2), "powr": simple("pow", 2), "step": simple("step", 2),
    "mix": simple("mix", 3), "fma": simple("fma", 3), "smoothstep": helped("h_smoothstep", 3), "fmod": helped("h_fmod", 2),
    "min": extremum("min", "nmin"), "max": extremum("max", "nmax"), "fmin": extremum("min", "nmin"), "fmax": extremum("max", "nmax"),
    "min3": extremum("min", "nmin", 3), "max3": extremum("max", "nmax", 3), "clamp": extremum("clamp", "nclamp", 3),
    "saturate": saturate, "abs": absolute, "fabs": absolute, "select": select, "any": reduce("any"), "all": reduce("all"),
    "isnan": classify("isnan"), "isinf": classify("isinf"), "isfinite": classify("isfinite"),
    "dot": simple("dot", 2, scalar=True), "length": simple("length", scalar=True), "distance": simple("distance", 2, scalar=True),
    "length_squared": squared(False), "distance_squared": squared(True), "cross": simple("cross", 2), "reflect": simple("reflect", 2),
    "refract": refract, "faceforward": simple("faceforward", 3), "transpose": matrix("transpose"), "determinant": matrix("determinant"),
    "dfdx": derivative("dFdx"), "dfdy": derivative("dFdy"), "fwidth": derivative("fwidth"), "discard_fragment": discard,
    "is_function_constant_defined": defined, "simd_any": subgroup("subgroupAny"), "simd_all": subgroup("subgroupAll"),
    "popcount": bits("bitCount"), "reverse_bits": bits("bitfieldReverse"), "clz": bits("clz"),
    "atomic_load_explicit": atomic_call("load"), "atomic_store_explicit": atomic_call("store"), "atomic_exchange_explicit": atomic_call("atomicExchange"),
    **{f"atomic_fetch_{a}_explicit": atomic_call(b) for a, b in (("add", "atomicAdd"), ("sub", "sub"), ("or", "atomicOr"), ("and", "atomicAnd"),
                                                               ("xor", "atomicXor"), ("min", "atomicMin"), ("max", "atomicMax"))},
}


def accepts(name, args):
    return all(v.type.kind in ("scalar", "vec", "mat", "enum") for v in args)


def as_type(em, v, t):
    a, b = plain(v.type), plain(t)
    if a.kind not in ("scalar", "vec") or b.kind not in ("scalar", "vec") or a.elem.size * a.n != b.elem.size * b.n or BOOL in (a.elem, b.elem):
        em.fail(f"as_type cannot convert {v.type} to {t}")
    if a.elem is b.elem: return v
    if a.elem.size == b.elem.size:
        if a.elem.cls != "f" and b.elem.cls != "f": return Val(f"{b.glsl}({v.code})", t, pure=v.pure)
        if a.elem.size == 4:
            name = {("f", "u"): "floatBitsToUint", ("f", "i"): "floatBitsToInt", ("u", "f"): "uintBitsToFloat", ("i", "f"): "intBitsToFloat"}[a.elem.cls, b.elem.cls]
            return Val(f"{name}({v.code})", t, pure=v.pure)
        name = {("f", "u"): "float16BitsToUint16", ("f", "i"): "float16BitsToInt16", ("u", "f"): "uint16BitsToFloat16", ("i", "f"): "int16BitsToFloat16"}[a.elem.cls, b.elem.cls]
        return Val(f"{name}({v.code})", t, pure=v.pure)
    # through a 32-bit word
    word = {("half", 2): "packFloat2x16", ("uchar", 4): "pack32", ("ushort", 2): "pack32", ("char", 4): "pack32", ("short", 2): "pack32"}.get((a.elem.name, a.n))
    if word and b.n == 1: return as_type(em, Val(f"uint({word}({v.code}))", UINT, pure=v.pure), t)
    back = {("half", 2): "unpackFloat2x16", ("uchar", 4): "unpack8", ("ushort", 2): "unpack16"}.get((b.elem.name, b.n))
    if back and a.n == 1: return Val(f"{back}({as_type(em, v, UINT).code})", t, pure=v.pure)
    em.fail(f"as_type from {v.type} to {t} is not supported")


# ---- samplers and textures
DEFAULTS = {"index": None, "min": "nearest", "mag": "nearest", "mip": "none", "address": "clamp_to_edge", "compare": None,
            "maxAnisotropy": 1, "normalized": True}


def sampler_state(em, nodes):
    s = dict(DEFAULTS)
    for n in nodes:
        parts = [p for p in n.a if p != "metal"] if n.op in ("name", "call") else []
        if n.op == "call":
            value = evaluate(n.b[0], em.parser)
            if parts == ["max_anisotropy"] and value: s["maxAnisotropy"] = value
            else: em.fail(f"unsupported sampler option '{parts and parts[0]}'")
            continue
        if len(parts) != 2: em.fail("unsupported sampler option")
        key, value = parts
        if key == "coord": s["normalized"] = value == "normalized"
        elif key == "filter": s["min"] = s["mag"] = value
        elif key in ("min_filter", "mag_filter"): s[key[:3]] = value
        elif key == "mip_filter": s["mip"] = value
        elif key == "address": s["address"] = value
        elif key in ("s_address", "t_address", "r_address"): s["address" + key[0].upper()] = value
        elif key == "compare_func": s["compare"] = None if value == "never" else value
        else: em.fail(f"unsupported sampler option '{key}::{value}'")
    return s


def sampler_name(state):
    return f"s_{zlib.crc32(repr(sorted(state.items(), key=lambda x: x[0])).encode()):08x}"


def sampler(em, d):
    state = sampler_state(em, d.init.a if d.init else [])
    return Val(sampler_name(state), SAMPLER, parts=state)


def integer_coords(em, v, n):
    t = plain(v.type)
    if t.kind not in ("vec", "scalar") or t.n != n or t.elem.cls == "f": em.fail(f"texel coordinates have type {v.type}")
    return em.convert(v, vec(INT, n), True).code


def texel(em, t, code):
    """Converts a fetched 32-bit vector to what Metal returns for this texture."""
    if t.depth: return em.convert(Val(f"{code}.x", t.texel.elem, pure=True), t.elem, True)
    return em.convert(Val(code, t.texel, pure=True), vec(t.elem, 4), True)


def texture_method(em, tex, name, nodes):
    t, x = tex.type, tex.code
    size = {"get_width": 0, "get_height": 1, "get_depth": 2, "get_array_size": 2}
    if name in size:
        if t.storage: return Val(f"uint(imageSize({x}){'.' + 'xyz'[size[name]] if t.suffix != '1D' else ''})", UINT)
        lod = em.convert(em.expr(nodes[0]), INT, True).code if nodes else "0"
        return Val(f"uint(textureSize({x}{'' if t.shape == '2d_ms' else ', ' + lod}){'.' + 'xyz'[size[name]] if t.suffix != '1D' else ''})", UINT)
    if name == "get_num_mip_levels": return Val(f"uint(textureQueryLevels({x}))", UINT)
    args = [(None, n) for n in nodes]
    if name == "read":
        v = [em.expr(n) for n in nodes]
        need = 2 if t.arrayed else 1
        at = integer_coords(em, v[0], t.coords)
        if t.arrayed: at = f"ivec{t.coords + 1}({at}, {em.convert(v[1], INT, True).code})"
        if t.storage: return texel(em, t, f"imageLoad({x}, {at})")
        lod = em.convert(v[need], INT, True).code if len(v) > need else "0"
        return texel(em, t, f"texelFetch({x}, {at}, {lod})")
    if name == "write":
        v = [em.expr(n) if n.op != "init" else em.construct(vec(t.elem, 4), n.a) for n in nodes]
        if not t.storage: em.fail("the texture is not writable")
        value = em.convert(em.convert(v[0], vec(t.elem, 4)), t.texel, True).code
        at = integer_coords(em, v[1], t.coords)
        if t.arrayed: at = f"ivec{t.coords + 1}({at}, {em.convert(v[2], INT, True).code})"
        return Val(f"imageStore({x}, {at}, {value})", VOID, pure=False)
    if name not in ("sample", "sample_compare", "gather", "gather_compare"): em.fail(f"unsupported texture function '{name}'")
    s = em.expr(nodes[0])
    if s.type is not SAMPLER: em.fail("the first argument must be a sampler")
    em.code.use("sampler", s.code, s.parts)
    compare = name.endswith("compare")
    if bool(s.parts["compare"]) != compare and s.parts["index"] is None: em.fail("comparison samplers and sample_compare must go together")
    rest, options, offset, component = [], {}, None, 0
    for n in nodes[1:]:
        if n.op == "call" and n.a[-1] in ("level", "bias", "gradient2d", "gradient3d", "gradientcube", "min_lod_clamp"): options[n.a[-1]] = [em.expr(k) for k in n.b]
        elif n.op == "name" and n.a[-2:-1] == ["component"]: component = "xyzw".index(n.a[-1])
        else: rest.append(em.expr(n))
    fixed = 1 + t.arrayed + compare
    if len(rest) < fixed: em.fail(f"too few arguments to {name}")
    if len(rest) > fixed: offset = rest.pop()
    if len(rest) > fixed: em.fail(f"too many arguments to {name}")
    uv = em.convert(rest[0], vec(FLOAT, t.coords))
    parts, width = [uv.code], t.coords
    if t.arrayed: parts.append(em.convert(rest[1], FLOAT, True).code); width += 1
    if compare and name == "sample_compare": parts.append(em.convert(rest[-1], FLOAT).code); width += 1
    at = f"vec{width}({', '.join(parts)})" if len(parts) > 1 else parts[0]
    both = f"{t.sampler}{'Shadow' if compare else ''}({x}, {s.code})"
    tail = ""
    if offset is not None:
        if offset.const is None and not offset.cexpr: em.fail("texture offsets must be constant")
        tail = f", {em.convert(offset, vec(INT, min(t.coords, 3)), True).code}"
    off = "Offset" if tail else ""
    pure = uv.pure
    if name.startswith("gather"):
        extra = f", {em.convert(rest[-1], FLOAT).code}" if compare else ""
        code = f"textureGather{off}({both}, {at}{extra}{tail}{'' if compare else f', {component}'})"
        v = Val(code, vec(FLOAT, 4) if t.texel.elem is FLOAT else t.texel, pure=pure)
        return em.convert(v, vec(t.elem, 4), True)
    if "min_lod_clamp" in options: em.fail("min_lod_clamp is not supported")
    lod = None
    if "level" in options: lod = em.convert(options["level"][0], FLOAT).code
    elif em.stage != "fragment" and not options: lod = "0.0"       # no derivatives: Metal samples the base level
    if lod is not None: code = f"textureLod{off}({both}, {at}, {lod}{tail})"
    elif "bias" in options:
        if em.stage != "fragment": em.fail("bias() needs a fragment function")
        code = f"texture{off}({both}, {at}{tail}, {em.convert(options['bias'][0], FLOAT).code})"
    elif options:
        dx, dy = (em.convert(g, vec(FLOAT, t.coords)).code for g in next(iter(options.values())))
        code = f"textureGrad{off}({both}, {at}, {dx}, {dy}{tail})"
    else: code = f"texture{off}({both}, {at}{tail})"
    if compare: return em.convert(Val(code, FLOAT, pure=pure), t.elem, True)
    return texel(em, t, code)
