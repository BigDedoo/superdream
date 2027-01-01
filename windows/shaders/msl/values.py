"""Expression values: GLSL text plus what the translator knows about it."""
import math, struct as binary
from .types import *


class Val:
    """A GLSL expression.

    lv     may be assigned
    mem    text has the memory form of `type`; load() gives the value form
    addr   (base address text, constant offset, [(index text, stride)]) for memory
    const  integer value when known at compile time
    lit    Python number when this is a literal, so that it can be respelled
    cexpr  built from constants only
    pure   evaluating it twice is harmless
    parts  members of a struct of textures; the state of a sampler; a lambda
    """
    __slots__ = ("code", "type", "lv", "mem", "addr", "const", "lit", "cexpr", "pure", "parts", "space")

    def __init__(self, code, type, lv=False, mem=False, addr=None, const=None, lit=None, cexpr=False, pure=True, parts=None, space=None):
        self.code, self.type, self.lv, self.mem, self.addr = code, type, lv, mem, addr
        self.const, self.lit, self.cexpr, self.pure, self.parts, self.space = const, lit, cexpr, pure, parts, space


def float_text(x):
    try: single = binary.unpack("f", binary.pack("f", x))[0]
    except OverflowError: single = math.copysign(math.inf, x)
    if math.isinf(single): return "uintBitsToFloat(0x7f800000u)" if x > 0 else "uintBitsToFloat(0xff800000u)"
    if math.isnan(single): return "uintBitsToFloat(0x7fc00000u)"
    text = repr(float(x))
    return text if x >= 0 and not text.startswith("-") else f"({text})"


def literal(x, t):
    """A scalar constant of type t."""
    b = plain(t)
    if b is BOOL: return Val("true" if x else "false", t, const=int(bool(x)), lit=int(bool(x)), cexpr=True)
    if b.cls == "f":
        x = float(x)
        code = float_text(x) if b is FLOAT else f"float16_t({float_text(x)})"
        return Val(code, t, lit=x, cexpr=True)
    bits = b.size * 8
    x = int(x) & ((1 << bits) - 1)
    if b.cls == "i" and x >> (bits - 1): x -= 1 << bits
    if b is INT: code = str(x) if x >= 0 else "int(0x80000000u)" if x == -(1 << 31) else f"({x})"
    elif b is UINT: code = f"{x}u"
    elif b.size == 8: code = f"{x}{'l' if b.cls == 'i' else 'ul'}"
    else: code = f"{b.glsl}({x})"
    return Val(code, t, const=x, lit=x, cexpr=True)


def spelled(t, name=""):
    """Declaration text in value form: type, name and array bounds."""
    dims = ""
    while t.kind == "array":
        dims += f"[{t.n}]"
        t = t.elem
    return f"{t.glsl}{' ' if name else ''}{name}{dims}"


def array_ctor(t, items):
    return f"{spelled(t)}({', '.join(items)})"


def arithmetic(a, b):
    """C++'s usual arithmetic conversions for scalars."""
    a, b = (INT if t.rank < 3 else t for t in (a, b))
    if a is b: return a
    if a.cls == "f" or b.cls == "f": return max(a, b, key=lambda t: t.rank if t.cls == "f" else -1)
    if a.rank != b.rank: return max(a, b, key=lambda t: t.rank)
    return a if a.cls == "u" else b


def evaluate(node, parser):
    """Integer constant evaluation on the syntax tree; None when it is not constant."""
    from .parser import EnumValue, Global
    op = node.op
    if op == "num": return node.a if isinstance(node.a, int) else None
    if op == "paren": return evaluate(node.a, parser)
    if op == "sizeof": return node.a.size if isinstance(node.a, Type) else None
    if op == "name":
        if len(node.a) == 1 and node.a[0] in parser.consts: return parser.consts[node.a[0]]
        if any(node.a[0] in s for s in parser.locals): return None
        for s in parser.lookup(node.a)[:1]:
            if isinstance(s, EnumValue): return s.value
            if isinstance(s, Global) and s.decl.init and s.decl.style == "=" and not s.decl.attrs and s.type.kind == "scalar" and s.type.cls in "iub":
                return evaluate(s.decl.init, parser)
        return None
    if op == "un" and node.a in "-+!~":
        v = evaluate(node.b, parser)
        return None if v is None else {"-": -v, "+": v, "!": int(not v), "~": ~v}[node.a]
    if op == "construct" and node.a.kind == "scalar" and node.a.cls in "iub" and len(node.b.a) == 1:
        v = evaluate(node.b.a[0], parser)
        return None if v is None else literal(v, node.a).const
    if op == "?":
        c = evaluate(node.a, parser)
        return None if c is None else evaluate(node.b if c else node.c, parser)
    if op == "bin":
        a, b = evaluate(node.b, parser), evaluate(node.c, parser)
        return None if a is None or b is None else fold(node.a, a, b)
    return None


def fold(op, a, b):
    if op in "/%":
        if not b: return None
        q = abs(a) // abs(b) * (1 if (a < 0) == (b < 0) else -1)
        return q if op == "/" else a - b * q
    if op in ("<<", ">>") and not 0 <= b < 64: return None
    return int({"+": lambda: a + b, "-": lambda: a - b, "*": lambda: a * b, "<<": lambda: a << b, ">>": lambda: a >> b,
                "&": lambda: a & b, "|": lambda: a | b, "^": lambda: a ^ b, "&&": lambda: bool(a and b), "||": lambda: bool(a or b),
                "<": lambda: a < b, ">": lambda: a > b, "<=": lambda: a <= b, ">=": lambda: a >= b, "==": lambda: a == b,
                "!=": lambda: a != b}[op]())
