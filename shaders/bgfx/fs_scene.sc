$input v_world, v_normal, v_texcoord0, v_light

#include <bgfx_shader.sh>

SAMPLER2D(s_diffuse, 0);
SAMPLER2D(s_normal, 1);
SAMPLER2D(s_shadow, 2);

uniform vec4 u_lightPos;
uniform vec4 u_eyePos;
uniform vec4 u_params; // x shading, y shadows, z hasDiffuse, w hasNormal

void main()
{
	vec3 n = normalize(v_normal);
	vec3 albedo = vec3(0.78, 0.78, 0.78);
	if (u_params.z > 0.5 && u_params.x > 1.5)
	{
		albedo = texture2D(s_diffuse, v_texcoord0).xyz;
	}
	if (u_params.w > 0.5 && u_params.x > 2.5 && u_params.x < 3.5)
	{
		vec3 mapn = texture2D(s_normal, v_texcoord0).xyz * 2.0 - 1.0;
		n = normalize(n + mapn * 0.35);
	}

	vec3 l = normalize(u_lightPos.xyz - v_world);
	vec3 v = normalize(u_eyePos.xyz - v_world);
	float ndotl = max(dot(n, l), 0.0);
	vec3 r = reflect(-l, n);
	float spec = pow(max(dot(r, v), 0.0), 32.0);

	float shadow = 1.0;
	if (u_params.y > 0.5)
	{
		vec3 lp = v_light.xyz / v_light.w;
		lp = lp * 0.5 + 0.5;
		if (lp.x >= 0.0 && lp.x <= 1.0 && lp.y >= 0.0 && lp.y <= 1.0)
		{
			float closest = texture2D(s_shadow, lp.xy).x;
			if (lp.z - 0.01 > closest)
			{
				shadow = 0.35;
			}
		}
	}

	float intensity = 0.18 + shadow * (0.85 * ndotl + 0.35 * spec);
	if (u_params.x > 3.5)
	{
		if (intensity > 0.85) intensity = 1.0;
		else if (intensity > 0.55) intensity = 0.66;
		else if (intensity > 0.30) intensity = 0.40;
		else intensity = 0.22;
	}
	gl_FragColor = vec4(albedo * intensity, 1.0);
}
