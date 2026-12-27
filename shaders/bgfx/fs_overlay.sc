$input v_texcoord0

#include <bgfx_shader.sh>

SAMPLER2D(s_overlay, 0);

void main()
{
	vec4 c = texture2D(s_overlay, v_texcoord0);
	if (c.w < 0.01)
	{
		discard;
	}
	gl_FragColor = c;
}
