"""What the chrome's lines and fans must put into its buffers and draws: the cases of the geometry gate.

The gate is Anvil/Graphics/Vulkan/Tests/neon_vk_chrome_geometry_gate.pbi. compose() puts four things into it: the constants
and variables of the driver, the driver's own procedures, a reset, and the cases below. Every wanted value is worked out here
from the drawing alone, as Neon draws it: a line is a quad one pixel thick across its longer axis, a fan's outline is its
edges and the closing one, and a point in the buffer is a clip coordinate, rounded once.

A Fan or an outline goes through an index buffer: four corners a point (x, x+1, y+1, both), in a buffer of 32 bytes a point.
"""
from __future__ import annotations

from fractions import Fraction
import re

# Constants the gate needs, which validate_constants() and validate_vulkan_constants() hold against their owners.
FRONTEND = {"NEON_MAX_DRAWS": 4096, "NEON_MAX_VERTS": 262144, "NEON_MAX_TDRAWS": 2048, "NEON_MAX_TVERTS": 98304}
ADAPTER = {
    "NEON_VK_CHROME_OK": 0, "NEON_VK_CHROME_ERR_STATE": -21202, "NEON_VK_CHROME_ERR_CAPACITY": -21203,
    "NEON_VK_CHROME_VERTEX_BYTES": 24, "NEON_VK_CHROME_MAX_PATH_POINTS": 262144, "NEON_VK_CHROME_F_ONE": 0x3F800000,
    "NVC_CLIP_TAB_HALF": 8192, "NVC_PATH_NONE": 0, "NVC_PATH_FAN": 1, "NVC_PATH_LINES": 2,
}
VULKAN = {"VK_SUCCESS": 0, "VK_BUFFER_USAGE_INDEX_BUFFER_BIT": 0x40, "VK_PIPELINE_BIND_POINT_GRAPHICS": 0, "VK_INDEX_TYPE_UINT32": 1}

GLOBALS = (
    "nvcInFrame nvcError nvcDevice nvcCommand nvcMapped nvcVertexBuffer nvcVertices nvcDrawCount nvcMaxQuads nvcMaxVertexQuads "
    "nvcGridBatchActive nvcBoxBatchActive nvcPathKind nvcPathCount nvcPathError nvcFlatDraws nvcFlatVertices nvcTexDraws "
    "nvcTexVertices nvcTexGlyphs nvcBoxes nvcGlyphs nvcRuns nvcClipped nvcClipOn nvcPipeline nvcPipelineLayout nvcDescriptorSet "
    "nvcFanPipeline nvcLinePipeline nvcLineLayout nvcLineSelector nvcWhiteU0 nvcWhiteV0 nvcRotation nvcLogicalW nvcLogicalH "
    "nvcPhysicalW nvcPhysicalH nvcClipTabW nvcClipTabH nvcClipTabBaseX nvcClipTabBaseY").split()
PROCEDURES = (
    "nvcFail", "nvcBudgetReset", "nvcBudgetCan", "nvcBudgetVertices", "nvcVertex", "nvcLinePos", "nvcLineRecordAt", "nvcLineStreamDraw",
    "nvcOutlineSwap", "nvcFanListRelease", "nvcFanListDraw", "nvcOutlinePathReset", "nvcOutlineResetFrame", "nvcOutlineBufferRelease", "nvcOutlineRelease", "nvcOutlinePointLimit",
    "nvcOutlineEnsure", "nvcOutlineEdgeAt", "nvcOutlinePrepare", "nvcOutlineDrawRange", "nvcOutlineDraw",
    "NeonVkChromeFanBegin", "NeonVkChromeFanPoint", "NeonVkChromeFanOutline", "NeonVkChromeFanEnd",
    "NeonVkChromeLinesBegin", "NeonVkChromeLine", "NeonVkChromeLinesEnd",
)

# What the reset gives the driver, and the gate's own providers give back.
COMMAND, DEVICE, VERTEX_BUFFER, SELECTOR, INDEX_BUFFER = 77, 88, 71, 72, 501
PIPELINE, FAN, LINE, OUTLINE_LIST, OUTLINE_FAN = 61, 62, 63, 601, 602
WHITE_U, WHITE_V = 0x3A000000, 0x3B000000
QUADS = 28                                          # so many quads of 24-byte vertices fit into the gate's 4,224 bytes
POINTS = QUADS * 6 * 24 // 32                       # and so many points of an outline
STATE, CAPACITY = ADAPTER["NEON_VK_CHROME_ERR_STATE"], ADAPTER["NEON_VK_CHROME_ERR_CAPACITY"]


def constant(text: str, name: str, owner: str) -> int:
    found = re.findall(rf"(?mi)^\s*#{name}\s*=\s*(-?)\s*(\$[0-9A-F]+|\d+|#\w+)\s*(?:;.*)?\r?$", text)
    if len(found) != 1:
        raise AssertionError(f"{owner} gives #{name} {len(found)} times")
    sign, digits = found[0]
    if digits[0] == "#":                            # another constant's value
        return FRONTEND[digits[1:]]
    return (-1 if sign else 1) * (int(digits[1:], 16) if digits[0] == "$" else int(digits))


def _validate(text: str, wanted: dict[str, int], owner: str) -> None:
    for name, value in wanted.items():
        got = constant(text, name, owner)
        if got != value:
            raise AssertionError(f"{owner}'s #{name} is {got}, the geometry gate has {value}")


def validate_constants(hooks: str, adapter: str) -> None:
    _validate(hooks, FRONTEND, "Neon's frontend")
    _validate(adapter, ADAPTER, "the chrome")


def validate_vulkan_constants(core: str) -> None:
    _validate(core, VULKAN, "Vulkan 1.0")


def f32(value: Fraction) -> int:
    """The bits of the float32 nearest to an exact value, ties to even."""
    if value == 0:
        return 0
    sign, value = (0x80000000 if value < 0 else 0), abs(value)
    exponent = 0
    while value >= 2:
        value, exponent = value / 2, exponent + 1
    while value < 1:
        value, exponent = value * 2, exponent - 1
    scaled = value * (1 << 23)
    whole, rest = divmod(scaled.numerator, scaled.denominator)
    twice = 2 * rest - scaled.denominator
    whole += twice > 0 or (twice == 0 and whole & 1)
    return sign | ((exponent + 127) << 23) + whole - (1 << 23)


class Target:
    """The place on the screen, and the clip coordinates of a logical point there."""

    def __init__(self, width: int, height: int, rotation: int):
        self.width, self.height, self.rotation = width, height, rotation
        self.physical = (height, width) if rotation in (90, 270) else (width, height)

    def clip(self, x: int, y: int) -> tuple[int, int]:
        px, py = {0: (x, y), 90: (self.height - y, x), 180: (self.width - x, self.height - y), 270: (y, self.width - x)}[self.rotation]
        return tuple(f32(Fraction(2 * p - size, size)) for p, size in zip((px, py), self.physical))


class Case:
    """One procedure of the gate: what it does, and what it then has to find."""

    def __init__(self, name: str, target: Target, fan: int = FAN):
        self.name, self.target, self.wanted = name, target, []
        self.lines = [f"nvgReset({target.width}, {target.height}, {target.rotation}, {fan})"]

    def do(self, text: str) -> None:
        self.lines.append(text)

    def is_(self, value: str, wanted: int) -> None:
        self.wanted.append(wanted)
        self.lines.append(f"NvgCheck({value}, {wanted if -(1 << 31) <= wanted < (1 << 31) else f'${wanted:X}'})")

    def fan(self, points, begin: bool = True) -> None:
        if begin:
            self.is_("NeonVkChromeFanBegin()", 0)
        for x, y in points:
            self.do(f"NeonVkChromeFanPoint({x}, {y})")

    def floats(self, offset: int, pairs) -> None:
        for i, bits in enumerate(b for pair in pairs for b in pair):
            self.is_(f"PeekL(nvcMapped + {offset + i * 4}) & $FFFFFFFF", bits)

    def corners(self, offset: int, points) -> None:
        """The four corners of every point of an outline."""
        for i, (x, y) in enumerate(points):
            self.floats(offset + i * 32, [self.target.clip(x + dx, y + dy) for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1))])

    def indices(self, offset: int, values) -> None:
        for i, value in enumerate(values):
            self.is_(f"PeekL(@nvgIndex[64] + {offset + i * 4})", value)

    def record(self, row: int, **wanted: int) -> None:
        """A draw the driver recorded; kind 0 has vertices, kind 1 indices."""
        slots = "kind first count instances pipeline vertex0 vertex1 offset0 offset1 index colour command".split()
        wanted.setdefault("command", COMMAND)
        for name, value in wanted.items():
            self.is_(f"nvgRecord[{row * 12 + slots.index(name)}]", value)

    def left(self, vertices: int, draws: int) -> None:
        """What a primitive leaves behind: its cursors, the ordinary pipeline and vertex buffer, no path and no fault."""
        for value, wanted in (("nvcVertices", vertices), ("nvcDrawCount", draws), ("nvgRecords", draws), ("nvgPipeline", PIPELINE),
                              ("nvgVertex0", VERTEX_BUFFER), ("nvgOffset0", 0), ("nvgProviderFault", 0)):
            self.is_(value, wanted)

    def closed(self) -> None:
        for value in ("nvcPathKind", "nvcPathCount", "nvcPathError"):
            self.is_(value, 0)

    def text(self) -> str:
        return f"Procedure {self.name}()\n  " + "\n  ".join(self.lines) + "\nEndProcedure\n"


def slots(size: int) -> int:
    return -(-size // 24)


def edge(a: int, b: int, p, q) -> list[int]:
    """Two triangles of an edge from corner a to corner b: thick in y where it runs along x, and the other way round."""
    if p == q:
        return [a, a + 1, a + 3, a, a + 3, a + 2]
    side = 2 if abs(q[0] - p[0]) >= abs(q[1] - p[1]) else 1
    return [a, b, b + side, a, b + side, a + side]


def line_corners(p, q):
    (x, y), (u, v) = p, q
    if p == q:
        return (x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)
    if abs(u - x) >= abs(v - y):
        return (x, y), (u, v), (u, v + 1), (x, y + 1)
    return (x, y), (u, v), (u + 1, v), (x + 1, y)


SQUARE = ((10, 10), (30, 10), (30, 30), (10, 30))
LINES = (((2, 3), (8, 3)), ((4, 5), (4, 11)), ((1, 1), (5, 5)), ((7, 9), (7, 9)), ((9, 2), (3, 4)))


def _lines(case: Case) -> None:
    """Horizontal, vertical, diagonal, a point and one backwards; then a second batch behind the first."""
    first = 0
    for number, batch in enumerate((LINES, LINES[1:2])):
        case.is_("NeonVkChromeLinesBegin()", 0)
        for (x, y), (u, v) in batch:
            case.do(f"NeonVkChromeLine({x}, {y}, {u}, {v})")
        case.is_(f"NeonVkChromeLinesEnd({1000 + number})", 0)
        case.record(number, kind=0, first=0, count=4, instances=len(batch), pipeline=LINE, vertex0=SELECTOR, vertex1=VERTEX_BUFFER,
                    offset0=0, offset1=first * 24, colour=1000 + number)
        for i, (p, q) in enumerate(batch):
            clip = [case.target.clip(*c) for c in line_corners(p, q)]
            case.floats(first * 24 + i * 32, [[c[0] for c in clip], [c[1] for c in clip]])
        first += slots(len(batch) * 32)
        case.left(first, number + 1)
        case.closed()


def _outline_then_fill(case: Case, fan: bool) -> None:
    """An outline, the same again, one more point, and the fill: every range is written once and drawn as often as asked."""
    points = SQUARE + ((5, 20),)
    corner = [i * 4 for i in range(4)] + [slots(4 * 32) * 3]                    # the fifth begins a new 24-byte slot
    triangles = POINTS * 28
    closings = triangles if fan else triangles + POINTS * 12
    case.fan(points[:4])
    for turn in range(2):
        case.is_(f"NeonVkChromeFanOutline({2001 + turn})", 0)
        case.record(turn * 2, kind=1, first=0, count=18, instances=1, pipeline=OUTLINE_LIST, vertex0=VERTEX_BUFFER, offset0=0,
                    index=INDEX_BUFFER, colour=2001 + turn)
        case.record(turn * 2 + 1, kind=1, first=closings // 4, count=6, instances=1, pipeline=OUTLINE_LIST, colour=2001 + turn)
        case.left(slots(4 * 32), turn * 2 + 2)
        case.is_("nvcOutlineClosingsUsed", 1)
    case.corners(0, points[:4])
    case.fan(points[4:], begin=False)
    case.is_("NeonVkChromeFanOutline(2003)", 0)
    case.record(4, kind=1, first=0, count=24, colour=2003)
    case.record(5, kind=1, first=closings // 4 + 6, count=6, colour=2003)
    case.corners(slots(4 * 32) * 24, points[4:])
    used = slots(4 * 32) + slots(32)
    case.left(used, 6)
    case.is_("NeonVkChromeFanEnd(2004)", 0)
    if fan:
        case.record(6, kind=1, first=POINTS * 24 // 4, count=5, instances=1, pipeline=OUTLINE_FAN, index=INDEX_BUFFER, colour=2004)
    else:
        case.record(6, kind=1, first=triangles // 4 + 6, count=9, instances=1, pipeline=OUTLINE_LIST, index=INDEX_BUFFER, colour=2004)
        case.indices(triangles + 24, [c for i in range(2, 5) for c in (corner[0], corner[i - 1], corner[i])])
    case.left(used, 7)
    case.closed()
    case.indices(0, [c for i in range(1, 5) for c in edge(corner[i - 1], corner[i], points[i - 1], points[i])])
    case.indices(closings, edge(corner[3], corner[0], points[3], points[0]) + edge(corner[4], corner[0], points[4], points[0]))
    case.indices(POINTS * 24, corner)
    case.is_("nvcFlatDraws", 4)
    case.is_("nvgCreates", 1)
    # A second fan in the frame goes behind the first.
    case.fan(SQUARE[:3])
    case.is_("NeonVkChromeFanOutline(2005)", 0)
    case.record(7, kind=1, first=4 * 6, count=12, colour=2005)
    case.record(8, kind=1, first=closings // 4 + 12, count=6, colour=2005)
    case.left(used + slots(3 * 32), 9)
    case.is_("NeonVkChromeFanEnd(2006)", 0)
    case.left(used + slots(3 * 32), 10)


def _fill(case: Case, fan: bool) -> None:
    """A fill nobody outlined: ordinary vertices, as a fan where the driver has one, or with a list of indices."""
    for number in range(2):
        first = number * 4
        case.fan(SQUARE)
        case.is_(f"NeonVkChromeFanEnd({3000 + number})", 0)
        if fan:
            case.record(number, kind=0, first=first, count=4, instances=1, pipeline=FAN, vertex0=VERTEX_BUFFER, colour=3000 + number)
        else:
            case.record(number, kind=1, first=number * 6, count=6, instances=1, pipeline=PIPELINE, vertex0=VERTEX_BUFFER,
                        index=INDEX_BUFFER, colour=3000 + number)
            case.indices(number * 24, [first, first + 1, first + 2, first, first + 2, first + 3])
        one = ADAPTER["NEON_VK_CHROME_F_ONE"]
        for i, point in enumerate(SQUARE):
            case.floats((first + i) * 24, [case.target.clip(*point), (WHITE_U, WHITE_V), (one, one)])
        case.left(first + 4, number + 1)
        case.closed()
        case.is_("nvcFlatDraws", number + 1)


def _small(case: Case) -> None:
    """Too few points draw nothing, and what is not open cannot be ended or added to."""
    case.fan(SQUARE[:1])
    case.is_("NeonVkChromeFanOutline(1)", 0)
    case.is_("NeonVkChromeFanEnd(1)", 0)
    case.fan(SQUARE[:2])
    case.is_("NeonVkChromeFanEnd(1)", 0)
    case.is_("NeonVkChromeLinesBegin()", 0)
    case.is_("NeonVkChromeLinesEnd(1)", 0)
    case.is_("nvgRecords", 0)
    case.is_("nvcVertices", 0)
    case.is_("NeonVkChromeFanEnd(1)", STATE)
    case.is_("NeonVkChromeFanOutline(1)", STATE)
    case.is_("NeonVkChromeLinesEnd(1)", STATE)
    case.is_("NeonVkChromeFanBegin()", 0)
    case.is_("NeonVkChromeFanBegin()", STATE)
    case.is_("NeonVkChromeLinesBegin()", STATE)
    case.is_("NeonVkChromeLinesEnd(1)", STATE)
    case.is_("nvcPathKind", ADAPTER["NVC_PATH_FAN"])
    case.do("NeonVkChromeLine(1, 1, 2, 2)")             # a line inside a fan is an error of the fan
    case.is_("NeonVkChromeFanEnd(1)", STATE)
    case.closed()
    for flag in ("nvcGridBatchActive", "nvcBoxBatchActive"):
        case.do(f"{flag} = 1")
        case.is_("NeonVkChromeFanBegin()", STATE)
        case.is_("NeonVkChromeLinesBegin()", STATE)
        case.do(f"{flag} = 0")
    case.do("nvcInFrame = 0")
    case.is_("NeonVkChromeFanBegin()", STATE)
    case.is_("NeonVkChromeLinesBegin()", STATE)
    case.is_("nvgProviderFault", 0)


def _full(case: Case, fan: bool) -> None:
    """Whatever runs out, a primitive is refused before it wrote or drew anything, and the next one that fits is drawn."""
    end = QUADS * 6
    limits = (("nvcVertices", end - slots(4 * 32) + 1, 0), ("nvcDrawCount", 100 - 1, 0), ("avkRecordedDrawFreeCount", 1, 64),
              ("nvcFlatDraws", FRONTEND["NEON_MAX_DRAWS"], 0))
    for name, full, room in limits:
        case.fan(SQUARE)
        case.do(f"{name} = {full}")
        case.is_("NeonVkChromeFanOutline(1)", CAPACITY)
        case.is_(name, full)
        for value, wanted in (("nvgRecords", 0), ("nvcOutlinePointsUsed", 0), ("nvcOutlineEdgesUsed", 0), ("nvcFanIndexedStart", -1),
                              ("nvcPathCount", 4), ("nvcPathError", 0), ("PeekL(nvcMapped)", 0)):
            case.is_(value, wanted)
        case.do(f"{name} = {room}")
        case.is_("NeonVkChromeFanEnd(1)", 0)                # the same fan can still be filled
        case.is_("nvgRecords", 1)
        case.closed()
        case.do(f"nvgReset({case.target.width}, {case.target.height}, 0, {FAN if fan else 0})")
    fills = (("nvcVertices", end - 3, 0), ("nvcDrawCount", 100, 0), ("nvcFlatDraws", FRONTEND["NEON_MAX_DRAWS"], 0))
    for name, full, room in fills + (() if fan else (("avkRecordedDrawFreeCount", 0, 64),)):
        case.fan(SQUARE)
        case.do(f"{name} = {full}")
        case.is_("NeonVkChromeFanEnd(1)", CAPACITY)
        case.is_(name, full)
        case.is_("nvgRecords", 0)
        case.closed()                                       # an end closes, whatever it says
        case.do(f"{name} = {room}")
    for name, full, room in (("nvcVertices", end - slots(2 * 32) + 1, 0), ("nvcDrawCount", 100, 0), ("nvcFlatDraws", FRONTEND["NEON_MAX_DRAWS"], 0)):
        case.is_("NeonVkChromeLinesBegin()", 0)
        case.do("NeonVkChromeLine(1, 1, 5, 1) : NeonVkChromeLine(1, 2, 5, 2)")
        case.do(f"{name} = {full}")
        case.is_("NeonVkChromeLinesEnd(1)", CAPACITY)
        case.is_(name, full)
        case.is_("nvgRecords", 0)
        case.closed()
        case.do(f"{name} = {room}")
    # More points than a path holds, and more vertices than Neon has: the path keeps the error until its end.
    for name, full, room in (("nvcPathCount", ADAPTER["NEON_VK_CHROME_MAX_PATH_POINTS"], None), ("nvcFlatVertices", FRONTEND["NEON_MAX_VERTS"], 0)):
        for begin, add, finish in (("NeonVkChromeFanBegin()", "NeonVkChromeFanPoint(9, 9)", "NeonVkChromeFanEnd(1)"),
                                   ("NeonVkChromeLinesBegin()", "NeonVkChromeLine(9, 9, 8, 8)", "NeonVkChromeLinesEnd(1)")):
            case.is_(begin, 0)
            case.do(f"{name} = {full} : {add}")
            case.is_("nvcPathError", CAPACITY)
            if room is not None:
                case.do(f"{name} = {room}")
            case.is_(finish, CAPACITY)
            case.is_("nvgRecords", 0)
            case.closed()
    case.fan(SQUARE)
    case.is_("NeonVkChromeFanEnd(1)", 0)
    case.is_("nvgRecords", 1)
    case.is_("nvgProviderFault", 0)


def _broken(case: Case) -> None:
    """A buffer, its memory or a pipeline that cannot be had: nothing is kept, nothing drawn, and the next try starts afresh."""
    for name, code, destroyed, freed in (("nvgCreateRc", -7, 0, 0), ("nvgMapRc", -5, 1, 1), ("nvgPipelineRc", -9, 1, 1)):
        case.do("nvgBufferDestroys = 0 : nvgFrees = 0")
        case.fan(SQUARE)
        case.do(f"{name} = {code}")
        case.is_("NeonVkChromeFanOutline(1)", code)
        for value, wanted in (("nvcOutlineBuffer", 0), ("nvcOutlineMemory", 0), ("nvcOutlineMapped", 0), ("nvcOutlinePointCapacity", 0),
                              ("nvgBufferDestroys", destroyed), ("nvgFrees", freed), ("nvgRecords", 0), ("nvcVertices", 0), ("nvcPathCount", 4)):
            case.is_(value, wanted)
        case.do(f"{name} = 0")
        case.is_("NeonVkChromeFanEnd(1)", 0)
        case.do("nvcVertices = 0 : nvcDrawCount = 0 : nvcFlatDraws = 0 : nvgRecords = 0")
    case.fan(SQUARE)
    case.do("nvgDrawStateRc = -11")
    case.is_("NeonVkChromeFanOutline(1)", -11)
    case.is_("nvgRecords", 0)
    case.is_("nvgPipeline", PIPELINE)
    case.do("nvgDrawStateRc = 0")
    case.is_("NeonVkChromeFanOutline(1)", 0)                # what the first try wrote is there and is drawn now
    case.left(slots(4 * 32), 2)
    case.is_("NeonVkChromeFanEnd(1)", 0)
    case.is_("nvgProviderFault", 0)


def cases() -> tuple[str, list[int]]:
    """The gate's cases as text, and all they want to find, in order."""
    made = []

    def add(name: str, body, *extra, target: Target | None = None, fan: int = FAN) -> None:
        case = Case(name, target or Target(64, 128, 0), fan)
        body(case, *extra)
        made.append(case)

    for rotation in (0, 90, 180, 270):
        add(f"nvgLines{rotation}", _lines, target=Target(800, 480, rotation))
    for fan in (FAN, 0):
        add(f"nvgOutline{fan}", _outline_then_fill, bool(fan), target=Target(640, 360, 90 if fan else 180), fan=fan)
        add(f"nvgFill{fan}", _fill, bool(fan), target=Target(1280, 800, 270 if fan else 0), fan=fan)
        add(f"nvgFull{fan}", _full, bool(fan), fan=fan)
    add("nvgSmall", _small)
    add("nvgBroken", _broken)
    return "\n".join(case.text() for case in made) + "; calls: " + " : ".join(f"{case.name}()" for case in made), [w for case in made for w in case.wanted]


RESET = f"""Procedure nvgReset(width.i, height.i, rotation.i, fan.i)
  Define i.i
  nvcOutlineRelease() : nvcBudgetReset()
  For i = 0 To 4223 : nvgVertex[i] = 0 : Next
  For i = 0 To 767 : nvgRecord[i] = -1 : Next
  nvgRecords = 0 : nvgPipeline = 0 : nvgVertex0 = 0 : nvgVertex1 = 0 : nvgOffset0 = 0 : nvgOffset1 = 0 : nvgIndexBuffer = 0
  nvgCreates = 0 : nvgMaps = 0 : nvgPipelineCreates = 0 : nvgBufferDestroys = 0 : nvgFrees = 0 : nvgProviderFault = 0
  nvgCreateRc = 0 : nvgMapRc = 0 : nvgPipelineRc = 0 : nvgDrawStateRc = 0
  nvcInFrame = 1 : nvcError = 0 : nvcDevice = {DEVICE} : nvcCommand = {COMMAND}
  nvcMapped = @nvgVertex[64] : nvcVertexBuffer = {VERTEX_BUFFER} : nvcLineSelector = {SELECTOR}
  nvcVertices = 0 : nvcDrawCount = 0 : nvcMaxQuads = 100 : nvcMaxVertexQuads = {QUADS} : avkRecordedDrawFreeCount = 64
  nvcGridBatchActive = 0 : nvcBoxBatchActive = 0 : nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  nvcPipeline = {PIPELINE} : nvcFanPipeline = fan : nvcLinePipeline = {LINE}
  nvcWhiteU0 = ${WHITE_U:X} : nvcWhiteV0 = ${WHITE_V:X}
  nvcRotation = rotation : nvcLogicalW = width : nvcLogicalH = height
  nvcPhysicalW = width : nvcPhysicalH = height
  If rotation = 90 Or rotation = 270 : nvcPhysicalW = height : nvcPhysicalH = width : EndIf
  vkCmdBindPipeline(nvcCommand, 0, nvcPipeline)          ; a frame begins with these two bound
  nvgVertex0 = nvcVertexBuffer
EndProcedure
"""


def compose(source: str, adapter: str, procedure_body) -> tuple[str, list[int]]:
    """The gate with everything in it, and the values it wants."""
    text, wanted = cases()
    text, calls = text.rsplit("; calls: ", 1)
    declared = [f"#{name} = {value}" for table in (FRONTEND, ADAPTER, VULKAN) for name, value in table.items()]
    declared += ["Global " + ", ".join(f"{name}.i" for name in GLOBALS[i:i + 8]) for i in range(0, len(GLOBALS), 8)]
    declared += re.findall(r"(?m)^Global (?:nvcOutline|nvcFanIndexed|nvcFanList|nvcOtherOutline|nvcOtherFanList)[^\r\n]*", adapter)
    declared += [f"Global Dim {name}.i[#NEON_VK_CHROME_MAX_PATH_POINTS]" for name in ("nvcPathX", "nvcPathY")]
    declared += [f"Global Dim {name}.i[#NVC_CLIP_TAB_HALF * 4]" for name in ("nvcClipTabX", "nvcClipTabY")]
    for marker, new in (("; @GEOMETRY_DECLARATIONS@", "\n".join(declared)),
                        ("; @PRODUCTION_GEOMETRY@", "\n\n".join(procedure_body(adapter, name) for name in PROCEDURES)),
                        ("; @GEOMETRY_RESET@", RESET + "\n" + text), ("; @GEOMETRY_CASES@", calls)):
        if source.count(marker) != 1:
            raise AssertionError(f"the geometry gate has no single {marker}")
        source = source.replace(marker, new)
    return source, wanted
