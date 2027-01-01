"""Lexer and parser for the C++ subset used by Metal shaders.

File scope is parsed eagerly. Function bodies keep their token range and are
parsed when a shader reaches them, looking up only names declared earlier in
the file, as C++ does. Templates are re-parsed for every instantiation.
"""
import re
from .types import *

TOKEN = re.compile(r"""
  (?P<ws>[ \t\r\f]+|\\\n)
 |(?P<nl>\n)
 |(?P<line>^\#[^\n]*)
 |(?P<num>0[xX][0-9a-fA-F']+[uUlL]*|(?:\d[\d']*\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[fFhHuUlL]*)
 |(?P<id>[A-Za-z_]\w*)
 |(?P<str>"(?:[^"\\]|\\.)*")
 |(?P<op><<=|>>=|->|\+\+|--|<<|>>|<=|>=|==|!=|&&|\|\||\+=|-=|\*=|/=|%=|&=|\|=|\^=|::|[-+*/%&|^~!<>=?:;,.(){}\[\]])
""", re.X | re.M)
MARKER = re.compile(r'#\s*(?:line\s+)?(\d+)\s+"((?:[^"\\]|\\.)*)"')
SPACES = {"constant", "device", "thread", "threadgroup", "ray_data", "object_data"}
SKIP = {"static", "inline", "constexpr", "const", "volatile", "extern", "register", "__attribute__"}
STAGES = {"vertex", "fragment", "kernel"}
TEXTURES = re.compile(r"^(texture|depth)(1d|2d|3d|cube)(_array)?(_ms)?$")
BINARY = {"*": 10, "/": 10, "%": 10, "+": 9, "-": 9, "<<": 8, ">>": 8, "<": 7, ">": 7, "<=": 7, ">=": 7,
          "==": 6, "!=": 6, "&": 5, "^": 4, "|": 3, "&&": 2, "||": 1}
ASSIGN = {"=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="}


def lex(text, file):
    """Tokens as parallel lists (kind, text, (file, line)) from preprocessed source."""
    kinds, texts, lines = [], [], []
    line, at, where = 1, 0, (file, 1)
    for m in TOKEN.finditer(text):
        if m.start() != at:
            raise CompileError(f"unexpected character {text[at]!r}", where)
        at, kind = m.end(), m.lastgroup
        if kind == "nl":
            line += 1
            where = (file, line)
        elif kind == "line":
            mark = MARKER.match(m.group())
            if mark:
                line, file = int(mark[1]) - 1, mark[2].replace("\\\\", "/").replace("\\", "/")
        elif kind != "ws":
            kinds.append(kind); texts.append(m.group()); lines.append(where)
        elif "\n" in m.group():
            line += 1
            where = (file, line)
    if at != len(text):
        raise CompileError(f"unexpected character {text[at]!r}", where)
    kinds.append("eof"); texts.append(""); lines.append(where)
    return kinds, texts, lines


class Node:
    __slots__ = ("op", "where", "a", "b", "c", "d")
    def __init__(self, op, where, a=None, b=None, c=None, d=None):
        self.op, self.where, self.a, self.b, self.c, self.d = op, where, a, b, c, d


class Decl:
    """A parameter or variable. ref is None, 'value' (reference) and space the address space."""
    def __init__(self, name, type, space, ref, const, attrs, where, init=None, style=None):
        self.name, self.type, self.space, self.ref, self.const = name, type, space, ref, const
        self.attrs, self.where, self.init, self.style = attrs, where, init, style


class Func:
    def __init__(self, tu, scope, name, ret, params, body, pos, where, stage=None, template=None, start=None):
        self.tu, self.scope, self.name, self.ret, self.params = tu, scope, name, ret, params
        self.body, self.pos, self.where, self.stage = body, pos, where, stage
        self.template, self.start = template, start   # template parameter list and first token of the declaration
        self.bindings, self.instances, self.ast = {}, {}, None
        self.qualname = scope.qualify(name)

    def signature(self):
        return self.qualname, tuple((p.type.name, getattr(p.type, "uid", ""), p.space, p.ref) for p in self.params)


class Global:
    def __init__(self, tu, decl, qualname, pos):
        self.tu, self.decl, self.qualname, self.pos, self.type, self.name = tu, decl, qualname, pos, decl.type, decl.name


class EnumValue:
    def __init__(self, name, type, value):
        self.name, self.type, self.value = name, type, value


class Scope:
    def __init__(self, name="", parent=None):
        self.name, self.parent, self.symbols, self.using, self.children = name, parent, {}, [], {}

    def qualify(self, name):
        full, s = name, self
        while s and s.name:
            full, s = f"{s.name}::{full}", s.parent
        return full

    def add(self, name, pos, symbol):
        self.symbols.setdefault(name, []).append((pos, symbol))

    def here(self, name, pos, seen=None):
        """Symbols visible directly in this scope, including using-directives."""
        seen = seen if seen is not None else set()
        if id(self) in seen:
            return []
        seen.add(id(self))
        found = [s for p, s in self.symbols.get(name, ()) if p <= pos]
        for p, other in self.using:
            if p <= pos:
                found += other.here(name, pos, seen)
        return found


METAL = object()      # marks names looked up explicitly in namespace metal


class Parser:
    def __init__(self, tu, scope, at, bindings=None):
        self.tu, self.scope, self.i = tu, scope, at
        self.kinds, self.toks, self.lines = tu.kinds, tu.toks, tu.lines
        self.bindings = bindings or {}
        self.locals = [set()]       # names that hide types inside a function body
        self.consts = {}            # integer constants declared inside the body
        self.local_scope = None     # holds using-declarations made inside the body
        self.limit = None           # position for name lookup; None means the current token

    # ---- token helpers
    def where(self): return self.lines[self.i]
    def fail(self, text, where=None): raise CompileError(text, where or self.where())
    def peek(self, k=0): return self.toks[self.i + k]
    def is_(self, t): return self.toks[self.i] == t and self.kinds[self.i] != "str"

    def attribute_ahead(self): return self.toks[self.i] == "[" and self.toks[self.i + 1] == "["

    def take(self, t):
        if self.is_(t):
            self.i += 1
            return True
        return False

    def need(self, t):
        if not self.take(t):
            self.fail(f"expected '{t}' before '{self.peek()}'")

    def ident(self):
        if self.kinds[self.i] != "id":
            self.fail(f"expected a name before '{self.peek()}'")
        self.i += 1
        return self.toks[self.i - 1]

    def skip(self, open, close):
        """Step over a balanced group; the cursor is on the opening token."""
        depth, start = 0, self.i
        while True:
            t = self.toks[self.i]
            if t == open: depth += 1
            elif t == close: depth -= 1
            elif self.kinds[self.i] == "eof": self.fail(f"unbalanced '{open}'", self.lines[start])
            self.i += 1
            if depth == 0:
                return

    # ---- names
    def lookup(self, parts, scope=None):
        """All symbols a (qualified) name refers to, innermost scope first."""
        pos = self.limit if self.limit is not None else self.i
        if parts[0] == "metal" and len(parts) > 1:
            t = self.tu.builtins.get(parts[-1])
            return [t] if t else [METAL]
        s = scope or self.scope
        if len(parts) > 1:
            while s:
                inner = self.namespace(s, parts[:-1], pos)
                if inner:
                    return inner.here(parts[-1], pos)
                s = s.parent
            return []
        while s:
            found = s.here(parts[0], pos)
            if found:
                return found
            s = s.parent
        t = self.tu.builtins.get(parts[0])
        return [t] if t else []

    def namespace(self, scope, parts, pos):
        for p in parts:
            nxt = scope.children.get(p)
            if not nxt:
                nxt = next((c.children[p] for q, c in scope.using if q <= pos and p in c.children), None)
            if not nxt:
                return None
            scope = nxt
        return scope

    def qualified(self):
        self.take("::")
        parts = [self.ident()]
        while self.is_("::"):
            self.i += 1
            parts.append(self.ident())
        return parts

    def type_ahead(self):
        """Is the cursor on a type name (not hidden by a local variable)?"""
        if self.kinds[self.i] != "id":
            return False
        t = self.toks[self.i]
        if t in ("unsigned", "signed", "struct", "enum") or t in SPACES or t in ("const", "constexpr", "static", "auto"):
            return True
        if any(t in s for s in self.locals) and self.peek(1) != "::":
            return False
        if t in self.bindings:
            return isinstance(self.bindings[t], Type)
        if TEXTURES.match(t) or t in ("vec", "atomic", "matrix"):
            return self.peek(1) == "<"
        save = self.i
        parts = self.qualified()
        self.i = save
        if parts[0] == "metal" and len(parts) > 1 and TEXTURES.match(parts[1]):
            return True
        return any(isinstance(s, Type) for s in self.lookup(parts)[:1])

    # ---- types
    def type(self):
        """Base type without pointer or reference: (type, address space, const)."""
        space, const, base = None, False, None
        while True:
            t = self.toks[self.i]
            if t in SPACES: space = t; self.i += 1
            elif t in SKIP:
                const |= t in ("const", "constexpr")
                self.i += 1
                if t == "__attribute__": self.skip("(", ")")     # only inlining hints occur
            elif t in ("struct", "typename", "enum") and base is None: self.i += 1
            elif base is None: base = self.base_type()
            else: return base, space, const

    def base_type(self):
        t = self.toks[self.i]
        if t in ("unsigned", "signed"):
            self.i += 1
            sized = self.ident() if self.peek() in ("int", "char", "short", "long") else "int"
            return SCALAR[("u" if t == "unsigned" else "") + sized]
        if t in self.bindings and isinstance(self.bindings[t], Type):
            self.i += 1
            return self.bindings[t]
        where = self.where()
        parts = self.qualified()
        name = parts[-1]
        m = TEXTURES.match(name)
        if m and (len(parts) == 1 or parts[0] == "metal"):
            elem, access = FLOAT, "sample"
            if self.take("<"):
                elem, _, _ = self.type()
                if self.take(","):
                    self.qualified_access()
                    access = self.toks[self.i - 1]
                self.need(">")
            shape = m[2] + (m[3] or "") + (m[4] or "")
            return texture(shape, elem, access, m[1] == "depth")
        if name in ("vec", "atomic") and self.take("<"):
            elem, _, _ = self.type()
            n = None
            if self.take(","):
                n = self.constant_expression()
            self.need(">")
            return atomic(elem) if name == "atomic" else vec(elem, n)
        found = self.lookup(parts)
        if found and isinstance(found[0], Type):
            return found[0]
        self.fail(f"unknown type name '{'::'.join(parts)}'", where)

    def qualified_access(self):
        if self.qualified()[0] != "access":
            self.fail("expected a texture access qualifier")

    def attributes(self):
        """[[name(args), ...]] as a list of (name, argument token list)."""
        out = []
        while self.attribute_ahead():
            self.i += 2
            while True:
                name = self.ident()
                args = []
                if self.take("("):
                    depth = 1
                    while depth:
                        t = self.toks[self.i]
                        depth += (t == "(") - (t == ")")
                        self.i += 1
                        if depth: args.append(t)
                out.append((name, tuple(args)))
                if not self.take(","):
                    break
            self.need("]"); self.need("]")
        return out

    def declarator(self, base, space, const, needs_name=True):
        """One declarator after a base type: pointers, a reference, a name, arrays and attributes."""
        ref, t = None, base
        while True:
            if self.take("*"):
                t, space_of_pointer = pointer(t, space or "thread"), None
                if t.to.kind in ("texture", "sampler"): self.fail("pointers to resources are not supported")
                space, const = space_of_pointer, False
                while self.peek() in ("const", "constant", "thread", "device"): const |= self.ident() == "const"
            elif self.take("&"): ref = "value"
            else: break
        where = self.where()
        attrs = self.attributes()
        if self.is_("(") and self.peek(1) in ("&", "*"): self.fail("references and pointers to arrays are not supported")
        name = self.ident() if needs_name or self.kinds[self.i] == "id" else None
        dims = []
        while self.is_("[") and not self.attribute_ahead():
            self.i += 1
            dims.append(None if self.is_("]") else self.constant_expression())
            self.need("]")
        for n in reversed(dims):
            t = array(t, n)
        attrs += self.attributes()
        return Decl(name, t, space, ref, const, attrs, where)

    def constant_expression(self):
        where = self.where()
        value = self.tu.evaluate(self.ternary(), self)
        if value is None:
            self.fail("expression is not an integer constant", where)
        return value

    # ---- file scope
    def file(self):
        while self.kinds[self.i] != "eof":
            self.item()

    def item(self):
        t, start = self.toks[self.i], self.i
        if self.take(";"):
            return
        if t == "using":
            self.i += 1
            if self.take("namespace"):
                parts = self.qualified()
                if parts[0] != "metal":
                    other = self.find_namespace(parts)
                    self.scope.using.append((self.i, other))
            else:
                parts = self.qualified()
                if self.take("="):
                    self.scope.add(parts[0], self.i, self.type()[0])
                elif parts[0] != "metal":
                    found = self.lookup(parts)
                    if not found: self.fail(f"unknown name '{'::'.join(parts)}'")
                    for s in found: self.scope.add(parts[-1], self.i, s)
            return self.need(";")
        if t == "namespace":
            self.i += 1
            outer, unnamed = self.scope, self.is_("{")
            for part in ([""] if unnamed else self.qualified()):
                inner = self.scope.children.get(part)
                if not inner:
                    inner = self.scope.children[part] = Scope(part or "(unnamed)", self.scope)
                    if unnamed: self.scope.using.append((self.i, inner))
                self.scope = inner
            self.need("{")
            while not self.take("}"):
                self.item()
            self.scope = outer
            return
        if t == "static_assert":
            return self.static_assert()
        if t == "typedef":
            self.i += 1
            if self.is_("struct") or self.is_("enum"):
                base = self.struct_or_enum(True)
                self.scope.add(self.ident(), self.i, base)
            else:
                d = self.declarator(*self.type())
                self.scope.add(d.name, self.i, d.type)
            return self.need(";")
        template = None
        if t == "template":
            self.i += 1
            self.need("<")
            template = []
            while not self.take(">"):
                if self.peek() in ("typename", "class"):
                    self.i += 1
                    template.append((self.ident(), None))
                else:
                    base, _, _ = self.type()
                    template.append((self.ident(), base))
                if self.take("="): self.fail("default template arguments are not supported")
                self.take(",")
            start = self.i
        self.declaration(template, start)

    def find_namespace(self, parts):
        s = self.scope
        while s:
            found = self.namespace(s, parts, self.i)
            if found:
                return found
            s = s.parent
        self.fail(f"unknown namespace '{'::'.join(parts)}'")

    def static_assert(self):
        where = self.where()
        self.i += 1
        self.need("(")
        value = self.constant_expression()
        message = ""
        if self.take(","):
            message = self.peek()
            self.i += 1
        self.need(")"); self.need(";")
        self.tu.asserts += 1
        if not value:
            self.fail(f"static assertion failed {message}", where)

    def struct_or_enum(self, typedef=False):
        """struct/enum definition at the cursor; returns the type."""
        kind = self.ident()
        scoped = kind == "enum" and (self.take("class") or self.take("struct"))
        name = self.ident() if self.kinds[self.i] == "id" else f"(unnamed {self.where()[1]})"
        pos = self.i
        if kind == "enum":
            base = None
            if self.take(":"): base = self.type()[0]
            self.need("{")
            values, value = [], -1
            t = Enum(self.scope.qualify(name), base or INT)
            inner = Scope(name, self.scope)
            while not self.take("}"):
                n = self.ident()
                value = self.constant_expression() if self.take("=") else value + 1
                values.append(value)
                e = EnumValue(n, t, value)
                inner.add(n, 0, e)
                if not scoped: self.scope.add(n, self.i, e)
                self.take(",")
            self.scope.children.setdefault(name, inner)
            self.scope.add(name, pos, t)
            return t
        self.need("{")
        fields = []
        while not self.take("}"):
            if self.is_("static_assert"):
                self.static_assert(); continue
            base, space, const = self.type()
            while True:
                d = self.declarator(base, space, const)
                if self.is_("("): self.fail("member functions are not supported", d.where)
                if self.take("="): d.init = self.initializer()
                fields.append(Field(d.name, d.type, d.attrs, d.where, d.init))
                if not self.take(","): break
            self.need(";")
        t = struct(self.scope.qualify(name), fields)
        if not typedef or not name.startswith("("): self.scope.add(name, pos, t)
        return t

    def declaration(self, template, start):
        stage = None
        where = self.where()
        attrs = self.attributes()
        while self.peek() in STAGES or self.attribute_ahead():
            if self.attribute_ahead(): attrs += self.attributes()
            else: stage = self.ident()
        if self.peek() in ("struct", "enum") and (self.peek(1) == "{" or self.peek(2) in ("{", ":")) or self.is_("enum"):
            base, space, const = self.struct_or_enum(), None, False
            if self.take(";"): return
        elif self.is_("struct") and self.peek(2) == ";":
            self.fail("forward declared structs are not supported")
        elif template is not None and any(t is None or t for _, t in template):
            return self.template(template, start)
        else:
            base, space, const = self.type()
        while True:
            d = self.declarator(base, space, const)
            if self.is_("(") and self.parameter_list_ahead():
                return self.function(d, stage, None, start, attrs)
            if self.take("="): d.init, d.style = self.initializer(), "="
            elif self.is_("("): d.init, d.style = self.arguments(), "("
            elif self.is_("{"): d.init, d.style = self.initializer(), "{"
            if d.type.kind == "array" and d.type.n is None: d.type = array(d.type.elem, len(d.init.a))
            self.scope.add(d.name, self.i, Global(self.tu, d, self.scope.qualify(d.name), self.i))
            if not self.take(","): break
        self.need(";")

    def parameter_list_ahead(self):
        save, self.i = self.i, self.i + 1
        yes = self.is_(")") or self.attribute_ahead() or self.type_ahead()
        self.i = save
        return yes

    def parameters(self):
        self.need("(")
        out = []
        while not self.take(")"):
            if self.is_("void") and self.peek(1) == ")":
                self.i += 1; continue
            lead = self.attributes()
            d = self.declarator(*self.type(), needs_name=False)
            d.attrs += lead
            if self.take("="): d.init = self.initializer()
            out.append(d)
            if not self.is_(")"): self.need(",")
        return out

    def function(self, d, stage, template, start, attrs=()):
        params = self.parameters()
        attrs = list(attrs) + self.attributes()
        while self.peek() in ("const", "noexcept"): self.i += 1
        body = None
        if self.is_("{"):
            body = self.i
            self.skip("{", "}")
        else: self.need(";")
        f = Func(self.tu, self.scope, d.name, d.type, params, body, body or self.i, d.where, stage, template, start)
        f.attrs = attrs
        if template is None:
            sig = f.signature()
            for _, other in self.scope.symbols.get(d.name, ()):
                if isinstance(other, Func) and other.template is None and other.signature() == sig:
                    if f.body is not None and other.body is None:       # the definition of an earlier prototype
                        for p, q in zip(f.params, other.params): p.init = p.init or q.init
                        other.params, other.body, other.pos, other.where = f.params, f.body, f.pos, f.where
                    return
        self.scope.add(d.name, start, f)
        if stage: self.tu.entries.append(f)

    def template(self, template, start):
        """Register a template: step over the declaration, remembering where it starts."""
        for n, t in template:
            self.bindings[n] = Param(n) if t is None else 0
        try:
            base, space, const = self.type()
            d = self.declarator(base, space, const)
            self.function(d, None, template, start)
        finally:
            for n, _ in template: del self.bindings[n]

    def instantiate(self, func, bindings):
        """A Func for one set of template arguments, by parsing its declaration again."""
        key = tuple(bindings[n] if isinstance(bindings[n], int) else bindings[n].name for n, _ in func.template)
        if key not in func.instances:
            p = Parser(func.tu, func.scope, func.start, dict(bindings))
            p.limit = func.pos
            d = p.declarator(*p.type())
            f = Func(func.tu, func.scope, func.name, d.type, p.parameters(), func.body, func.pos, func.where)
            f.bindings, f.attrs = dict(bindings), []
            f.suffix = "_".join(str(k) for k in key)
            func.instances[key] = f
        return func.instances[key]

    # ---- statements
    def body(self):
        self.need("{")
        out = []
        self.locals.append(set())
        while not self.take("}"):
            out.append(self.statement())
        self.locals.pop()
        return out

    def block_or_statement(self):
        self.locals.append(set())
        s = self.statement()
        self.locals.pop()
        return s

    def statement(self):
        t, where = self.toks[self.i], self.where()
        if self.kinds[self.i] == "eof": self.fail("unexpected end of file")
        if t == "{": return Node("block", where, self.body())
        if t == ";":
            self.i += 1
            return Node("block", where, [])
        if t == "if":
            self.i += 1
            self.take("constexpr")
            self.need("(")
            self.locals.append(set())
            decl = self.local() if self.declaration_ahead() else None
            cond = Node("name", where, [decl.a[-1].name]) if decl else self.expression()
            self.need(")")
            then = self.block_or_statement()
            other = self.block_or_statement() if self.take("else") else None
            self.locals.pop()
            return Node("if", where, cond, then, other, decl)
        if t == "for":
            self.i += 1
            self.need("(")
            self.locals.append(set())
            init = None
            if not self.take(";"):
                init = self.local() if self.declaration_ahead() else Node("expr", where, self.expression())
                self.need(";")
            cond = None if self.is_(";") else self.expression()
            self.need(";")
            step = None if self.is_(")") else self.expression()
            self.need(")")
            body = self.block_or_statement()
            self.locals.pop()
            return Node("for", where, init, cond, step, body)
        if t == "while":
            self.i += 1
            self.need("(")
            cond = self.expression()
            self.need(")")
            return Node("while", where, cond, self.block_or_statement())
        if t == "do":
            self.i += 1
            body = self.block_or_statement()
            if not self.take("while"): self.fail("expected 'while'")
            self.need("(")
            cond = self.expression()
            self.need(")"); self.need(";")
            return Node("do", where, body, cond)
        if t == "switch":
            self.i += 1
            self.need("(")
            value = self.expression()
            self.need(")"); self.need("{")
            self.locals.append(set())
            items = []
            while not self.take("}"):
                w = self.where()
                if self.take("case"):
                    items.append(Node("case", w, self.ternary())); self.need(":")
                elif self.is_("default") and self.peek(1) == ":":
                    self.i += 2
                    items.append(Node("default", w))
                else: items.append(self.statement())
            self.locals.pop()
            return Node("switch", where, value, items)
        if t in ("break", "continue") and self.peek(1) == ";":
            self.i += 2
            return Node(t, where)
        if t == "return":
            self.i += 1
            value = None if self.is_(";") else self.initializer()
            self.need(";")
            return Node("return", where, value)
        if t == "static_assert":
            self.static_assert()
            return Node("block", where, [])
        if t == "using":
            if not self.local_scope:                # names introduced here belong to the function
                self.local_scope = self.scope = Scope("", self.scope)
            limit, self.limit = self.limit, None
            self.item()
            self.limit = limit
            self.scope.using = [(0, s) for _, s in self.scope.using]
            self.scope.symbols = {n: [(0, s) for _, s in found] for n, found in self.scope.symbols.items()}
            return Node("block", where, [])
        if t in ("goto", "struct", "union", "try", "asm"): self.fail(f"'{t}' is not supported here")
        if self.declaration_ahead():
            d = self.local()
            self.need(";")
            return d
        e = self.expression()
        self.need(";")
        return Node("expr", where, e)

    def declaration_ahead(self):
        t = self.toks[self.i]
        if t in SPACES or t in SKIP or t == "auto": return True
        if not self.type_ahead(): return False
        save = self.i
        try:
            self.type()
            while self.peek() in ("*", "&"): self.i += 1
            return self.kinds[self.i] == "id"
        except CompileError:
            return False
        finally:
            self.i = save

    def local(self):
        where, out = self.where(), []
        save = self.i
        while self.peek() in SKIP or self.peek() in SPACES: self.i += 1
        auto = self.take("auto")
        if auto:
            constexpr = any(self.toks[k] in ("const", "constexpr") for k in range(save, self.i))
            base, space, const = None, None, constexpr
        else:
            self.i = save
            base, space, const = self.type()
        while True:
            if auto:
                ref = "value" if self.take("&") else None
                w = self.where()
                d = Decl(self.ident(), None, None, ref, const, [], w)
            else: d = self.declarator(base, space, const)
            self.locals[-1].add(d.name)
            if self.take("="): d.init, d.style = self.initializer(), "="
            elif self.is_("("): d.init, d.style = self.arguments(), "("
            elif self.is_("{"): d.init, d.style = self.initializer(), "{"
            if d.type and d.type.kind == "array" and d.type.n is None: d.type = array(d.type.elem, len(d.init.a))
            self.consts.pop(d.name, None)
            if d.const and d.init and d.type and d.type.kind == "scalar" and d.type.cls in "iub" and d.style == "=":
                v = self.tu.evaluate(d.init, self)
                if v is not None: self.consts[d.name] = v
            out.append(d)
            if not self.take(","): break
        return Node("decl", where, out)

    # ---- expressions
    def initializer(self):
        if not self.is_("{"):
            return self.assignment()
        where = self.where()
        self.i += 1
        items = []
        while not self.take("}"):
            items.append(self.initializer())
            if not self.is_("}"): self.need(",")
        return Node("init", where, items)

    def arguments(self):
        where = self.where()
        self.need("(")
        out = []
        while not self.take(")"):
            out.append(self.initializer())
            if not self.is_(")"): self.need(",")
        return Node("args", where, out)

    def expression(self):
        e = self.assignment()
        while self.is_(","):
            where = self.where()
            self.i += 1
            e = Node("comma", where, e, self.assignment())
        return e

    def assignment(self):
        left = self.ternary()
        t = self.toks[self.i]
        if t in ASSIGN and self.kinds[self.i] == "op":
            where = self.where()
            self.i += 1
            return Node("assign", where, t, left, self.initializer())
        return left

    def ternary(self):
        cond = self.binary(1)
        if not self.is_("?"): return cond
        where = self.where()
        self.i += 1
        a = self.assignment()
        self.need(":")
        return Node("?", where, cond, a, self.assignment())

    def binary(self, level):
        left = self.unary()
        while True:
            op = self.toks[self.i]
            p = BINARY.get(op) if self.kinds[self.i] == "op" else None
            if p is None or p < level or (op in (">", ">>") and getattr(self, "in_template", False)): return left
            where = self.where()
            self.i += 1
            left = Node("bin", where, op, left, self.binary(p + 1))

    def unary(self):
        t, where = self.toks[self.i], self.where()
        if self.kinds[self.i] == "op":
            if t in ("-", "+", "!", "~", "++", "--", "*", "&"):
                self.i += 1
                return Node("un", where, t, self.unary())
            if t == "(":
                save = self.i
                self.i += 1
                if self.type_ahead():
                    try:
                        d = self.declarator(*self.type(), needs_name=False)
                        if d.name is None and self.take(")") and not self.is_("{"):
                            return Node("construct", where, d.type, Node("args", where, [self.unary()]))
                    except CompileError: pass
                self.i = save
        if t == "sizeof":
            self.i += 2
            if self.type_ahead():
                d = self.declarator(*self.type(), needs_name=False)
                self.need(")")
                return Node("sizeof", where, d.type)
            e = self.expression()
            self.need(")")
            return Node("sizeof", where, e)
        return self.postfix(self.primary())

    def postfix(self, e):
        while True:
            t, where = self.toks[self.i], self.where()
            if t in (".", "->"):
                self.i += 1
                name = self.ident()
                if t == "->": e = Node("un", where, "*", e)
                e = Node("method", where, e, name, self.arguments().a) if self.is_("(") else Node("member", where, e, name)
            elif t == "[":
                self.i += 1
                i = self.expression()
                self.need("]")
                e = Node("index", where, e, i)
            elif t in ("++", "--"):
                self.i += 1
                e = Node("post", where, t, e)
            elif t == "(" and e.op == "name":
                e = Node("call", where, e.a, self.arguments().a, e.b)
            else: return e

    def primary(self):
        t, kind, where = self.toks[self.i], self.kinds[self.i], self.where()
        if kind == "num":
            self.i += 1
            return number(t, where)
        if t == "(":
            self.i += 1
            e = self.expression()
            self.need(")")
            return Node("paren", where, e)
        if t == "[": return self.lambda_()
        if kind != "id": self.fail(f"unexpected '{t or 'end of file'}'")
        if t in ("true", "false"):
            self.i += 1
            return Node("num", where, int(t == "true"), BOOL)
        if t == "nullptr":
            self.i += 1
            return Node("null", where)
        if t in ("static_cast", "as_type", "reinterpret_cast", "const_cast"):
            if t in ("reinterpret_cast", "const_cast"): self.fail(f"{t} is not supported")
            self.i += 1
            self.need("<")
            to, _, _ = self.type()
            self.need(">")
            return Node("construct" if t == "static_cast" else "bitcast", where, to, self.arguments())
        if t in self.bindings and not isinstance(self.bindings[t], Type):
            self.i += 1
            return Node("num", where, int(self.bindings[t]), BOOL if isinstance(self.bindings[t], bool) else INT)
        if self.type_ahead():
            to, _, _ = self.type()
            if self.is_("("): return Node("construct", where, to, self.arguments())
            if self.is_("{"): return Node("construct", where, to, self.initializer())
            self.fail(f"unexpected type name '{t}'", where)
        parts = self.qualified()
        args = None
        if self.is_("<") and not any(parts[0] in s for s in self.locals):
            if any(isinstance(s, Func) and s.template is not None for s in self.lookup(parts)):
                self.i += 1
                args = []
                while not self.take(">"):
                    if self.type_ahead(): args.append(self.type()[0])
                    else:
                        self.in_template = True
                        n = self.binary(BINARY["+"])
                        self.in_template = False
                        args.append(bool(n.a) if n.op == "num" and n.b is BOOL else self.tu.evaluate(n, self))
                    self.take(",")
        return Node("name", where, parts, args)

    def lambda_(self):
        where = self.where()
        self.skip("[", "]")
        params = self.parameters() if self.is_("(") else []
        ret = None
        if self.take("->"): ret = self.type()[0]
        self.locals.append({p.name for p in params})
        body = self.body()
        self.locals.pop()
        return Node("lambda", where, params, body, ret)


def number(t, where):
    s = t.replace("'", "")
    if s[:2] in ("0x", "0X"):
        digits = s.rstrip("uUlL")
        v, tail = int(digits, 16), s[len(digits):].lower()
    else:
        digits = s.rstrip("fFhHuUlL")
        tail = s[len(digits):].lower()
        if "." in digits or "e" in digits.lower() or "f" in tail or "h" in tail:
            # Metal has no double: an unsuffixed literal is a float
            return Node("num", where, float(digits), HALF if "h" in tail else FLOAT)
        v = int(digits, 8) if len(digits) > 1 and digits[0] == "0" else int(digits)
    if "l" in tail: return Node("num", where, v, ULONG if "u" in tail else LONG)
    return Node("num", where, v, UINT if "u" in tail or 0x7fffffff < v <= 0xffffffff else INT if v <= 0xffffffff else LONG)


class Unit:
    """One translation unit."""
    def __init__(self, text, file, evaluate):
        self.file, self.evaluate = file, evaluate
        self.kinds, self.toks, self.lines = lex(text, file)
        self.builtins, self.entries, self.asserts = builtin_types(), [], 0
        self.root = Scope()
        Parser(self, self.root, 0).file()

    def parse_body(self, func):
        if func.ast is None:
            p = Parser(func.tu, func.scope, func.body, func.bindings)
            p.limit = func.pos
            p.locals.append({a.name for a in func.params})
            func.ast = p.body()
            func.body_scope = p.scope
        return func.ast

    def externals(self):
        """Functions with bodies that other files may link to."""
        out, todo = {}, [self.root]
        while todo:
            s = todo.pop()
            todo += s.children.values()
            for entries in s.symbols.values():
                for _, f in entries:
                    if isinstance(f, Func) and f.body is not None and f.template is None:
                        out[f.signature()] = f
        return out
