$input a_position, a_normal, a_texcoord0
$output v_world, v_normal, v_texcoord0, v_light

#include <bgfx_shader.sh>

uniform mat4 u_modelMtx;
uniform mat4 u_lightVP;

void main()
{
	vec4 world = mul(u_modelMtx, vec4(a_position, 1.0));
	v_world = world.xyz;
	v_normal = mul(u_modelMtx, vec4(a_normal, 0.0)).xyz;
	v_texcoord0 = a_texcoord0;
	v_light = mul(u_lightVP, world);
	gl_Position = mul(u_modelViewProj, vec4(a_position, 1.0));
}
