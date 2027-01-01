// Turns the colours already in the attachment round by one: [[color(0)]] as an argument
#ifdef MULTISAMPLED
layout(set = 0, binding = 112) uniform texture2DMS fetch0;
#define OLD texelFetch(fetch0, ivec2(gl_FragCoord.xy), gl_SampleID)
#else
layout(set = 0, binding = 112) uniform texture2D fetch0;
#define OLD texelFetch(fetch0, ivec2(gl_FragCoord.xy), 0)
#endif
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { result = vec4(OLD.gbr, 1); }
