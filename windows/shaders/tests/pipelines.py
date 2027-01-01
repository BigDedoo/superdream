"""Has the driver build a pipeline from every shader of the game, with layouts taken from shaders.json.

  python windows/shaders/tests/pipelines.py      (after windows/shaders/build.py)

Runs under the validation layer, which also reports a fragment input that its vertex function does not write. Stages are
paired as in the Swift sources: a fragment function goes with the vertex function named closest before it.
"""
import json, os, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
import build                    # noqa: E402
from gpu import Gpu, vk         # noqa: E402

os.environ["VK_LAYER_PATH"] = str(build.vulkan_bin())


# Pairs whose names Swift puts together from pieces or passes far apart. Nothing in Swift uses meadowShadow.
APART = [("controlVertex", "controlTrace"), ("controlVertex", "controlDevelop"), ("controlVertex", "controlLost"),    # ControlKeys.swift
         ("atmosphereTriangle", "atmosphereTrace"), ("atmosphereTriangle", "atmosphereBlend"),                        # MoveAtmosphere.swift
         ("fieldVertex", "shade"), ("fieldVertex", "shadeShore"), ("fieldVertex", "castShadow"),                      # Renderer.swift
         ("groveSoilVertex", "groveSoil"), ("groveLeaf", "grovePaint"), ("groveTuft", "grovePlain"),                  # Grove.swift
         ("tGroveSoilVertex", "tGroveSoil"), ("tGroveLeaf", "tGrovePaint"), ("tGroveTuft", "tGrovePlain"),
         ("inkVertex", "inkFragment"), ("inkVertex", "inkDepth"), ("fieldVertex", "meadowShadow"),
         ("ca_vertex", "ca_fragment")]                                                                                # QuartzCore/Compositor.swift


def supplied(*functions):
    """Every function constant given a value: true, or a number that selects something."""
    values = {}
    for f in functions:
        for c in f["constants"]: values[c["id"]] = 1 if c["type"] == "bool" else 8; values[c["definedId"]] = 1
    return values


def swift_pairs(functions):
    """{(vertex, fragment): where} from string literals in the Swift sources."""
    pairs = {}
    for path in sorted(build.IOS.rglob("*.swift")):
        vertex = None
        text = path.read_text("utf-8", errors="replace")
        for m in re.finditer(r'"(\w+)"', text):
            f = functions.get(m[1])
            if not f: continue
            if f["stage"] == "vertex": vertex = (m[1], m.start())
            elif f["stage"] == "fragment" and vertex and m.start() - vertex[1] < 400:
                pairs.setdefault((vertex[0], m[1]), f"{path.name}:{text.count(chr(10), 0, m.start()) + 1}")
    return pairs


def layout(gpu, *functions):
    kinds = {"sampled": vk.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, "storage": vk.VK_DESCRIPTOR_TYPE_STORAGE_IMAGE}
    slots = {}
    for f in functions:
        for t in f["textures"]: slots[t["binding"]] = kinds[t["kind"]]
        for t in f.get("framebufferFetch", []): slots[t["binding"]] = kinds["sampled"]
        for s in f["samplers"]: slots[s["binding"]] = vk.VK_DESCRIPTOR_TYPE_SAMPLER
    every = vk.VK_SHADER_STAGE_ALL
    bindings = [vk.VkDescriptorSetLayoutBinding(binding=b, descriptorType=k, descriptorCount=1, stageFlags=every) for b, k in sorted(slots.items())]
    sets = [vk.vkCreateDescriptorSetLayout(gpu.device, vk.VkDescriptorSetLayoutCreateInfo(pBindings=bindings), None)] if bindings else []
    return vk.vkCreatePipelineLayout(gpu.device, vk.VkPipelineLayoutCreateInfo(pSetLayouts=sets, pPushConstantRanges=[vk.VkPushConstantRange(stageFlags=every, offset=0, size=16)]), None)


def kernel(gpu, f, folder, constants={}):
    size = f.get("threadgroup") or [8, 8, 1]
    constants = {**constants, **dict(zip((2000, 2001, 2002), size))}
    stage = gpu.stage(folder / f["spv"], vk.VK_SHADER_STAGE_COMPUTE_BIT, constants)
    vk.vkCreateComputePipelines(gpu.device, vk.VK_NULL_HANDLE, 1, [vk.VkComputePipelineCreateInfo(stage=stage, layout=layout(gpu, f))], None)


def graphics(gpu, v, f, folder, spv=None, samples=vk.VK_SAMPLE_COUNT_1_BIT, constants=None):
    stages, colors = [gpu.stage(folder / v["spv"], vk.VK_SHADER_STAGE_VERTEX_BIT, constants)], 8 if f else 0
    if f: stages.append(gpu.stage(folder / (spv or f["spv"]), vk.VK_SHADER_STAGE_FRAGMENT_BIT, constants))
    rendering = vk.VkPipelineRenderingCreateInfo(viewMask=0, colorAttachmentCount=colors, pColorAttachmentFormats=[vk.VK_FORMAT_R16G16B16A16_SFLOAT] * colors,
                                                 depthAttachmentFormat=vk.VK_FORMAT_D32_SFLOAT)
    info = vk.VkGraphicsPipelineCreateInfo(
        pNext=rendering,
        pStages=stages, pVertexInputState=vk.VkPipelineVertexInputStateCreateInfo(),
        pInputAssemblyState=vk.VkPipelineInputAssemblyStateCreateInfo(topology=vk.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, primitiveRestartEnable=False),
        pViewportState=vk.VkPipelineViewportStateCreateInfo(pViewports=[vk.VkViewport(0, 8, 8, -8, 0, 1)], pScissors=[vk.VkRect2D(vk.VkOffset2D(0, 0), vk.VkExtent2D(8, 8))]),
        pRasterizationState=vk.VkPipelineRasterizationStateCreateInfo(polygonMode=vk.VK_POLYGON_MODE_FILL, cullMode=0, frontFace=vk.VK_FRONT_FACE_CLOCKWISE, lineWidth=1.0),
        pMultisampleState=vk.VkPipelineMultisampleStateCreateInfo(rasterizationSamples=samples),
        pDepthStencilState=vk.VkPipelineDepthStencilStateCreateInfo(depthTestEnable=True, depthWriteEnable=True, depthCompareOp=vk.VK_COMPARE_OP_LESS),
        pColorBlendState=vk.VkPipelineColorBlendStateCreateInfo(pAttachments=[vk.VkPipelineColorBlendAttachmentState(blendEnable=False, colorWriteMask=0)] * colors, blendConstants=[0.0] * 4),
        layout=layout(gpu, v, *([f] if f else [])), renderPass=vk.VK_NULL_HANDLE)
    vk.vkCreateGraphicsPipelines(gpu.device, vk.VK_NULL_HANDLE, 1, [info], None)


def main():
    folder = build.DEFAULT_OUT
    meta = json.loads((folder / "shaders.json").read_text())
    libraries = [("game", meta["functions"])] + [(k, v.get("functions", v)) for k, v in meta["libraries"].items()]
    gpu = Gpu(True)
    done = failed = shaders = 0
    for title, functions in libraries:
        pairs, used, jobs = swift_pairs(functions), set(), []
        for v, f in APART:
            if v in functions and f in functions: pairs.setdefault((v, f), "named apart")
        by_fragment = {}
        for (v, f), where in pairs.items(): by_fragment.setdefault(f, []).append((v, where))
        for n, f in functions.items():
            if f["stage"] == "vertex": continue
            if f["stage"] == "fragment" and n not in by_fragment: sys.exit(f"no vertex function known for {n}")
            for v, where in by_fragment.get(n, [(None, "")]):
                name = f"{v} + {n} ({where})" if v else n
                used.update((v, n))
                build_it = (lambda *a, v=v, f=f: graphics(gpu, functions[v], f, folder, *a)) if v else (lambda *a, f=f: kernel(gpu, f, folder, *a[2:]))
                jobs.append((name, build_it))
                if "spvMultisampled" in f: jobs.append((name + ", multisampled", lambda b=build_it, f=f: b(f["spvMultisampled"], vk.VK_SAMPLE_COUNT_4_BIT)))
                given = supplied(f, *([functions[v]] if v else []))
                if given: jobs.append((name + ", constants supplied", lambda b=build_it, g=given: b(None, vk.VK_SAMPLE_COUNT_1_BIT, g)))
        for v in functions:
            if functions[v]["stage"] == "vertex" and v not in used:
                used.add(v); jobs.append((f"{v} alone", lambda v=v: graphics(gpu, functions[v], None, folder)))
        shaders += len(used - {None})
        for name, job in jobs:
            gpu.messages.clear()
            try: job()
            except Exception as e: gpu.messages.append(type(e).__name__)
            done += 1
            if gpu.messages:
                failed += 1
                print(f"FAIL {name}"); [print("    " + m[:700]) for m in dict.fromkeys(gpu.messages)]
    print(f"{done - failed} of {done} pipelines from {shaders} shaders built without a validation message on {gpu.name}")
    return failed


if __name__ == "__main__":
    bad = main()
    sys.stdout.flush()
    os._exit(bool(bad))
