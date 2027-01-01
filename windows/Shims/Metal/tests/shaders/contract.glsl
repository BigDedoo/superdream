#version 460
#extension GL_EXT_buffer_reference : require
#extension GL_EXT_buffer_reference2 : require
#extension GL_EXT_scalar_block_layout : require
#extension GL_EXT_shader_explicit_arithmetic_types_int64 : require
#extension GL_EXT_samplerless_texture_functions : require
#extension GL_EXT_shader_image_load_formatted : require
#extension GL_KHR_shader_subgroup_vote : require
layout(buffer_reference, scalar) readonly buffer Table { uint64_t at[31]; };
layout(push_constant, scalar) uniform Push { Table vertexTable, fragmentTable; } push;
#define V(N) push.vertexTable.at[N]
#define F(N) push.fragmentTable.at[N]
