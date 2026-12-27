shader_type canvas_item;
// Masks a portrait texture to a soft-edged circle for map tokens.
uniform float feather = 0.02;
uniform float grey = 0.0;

void fragment() {
	// COLOR comes in as the texture times the drawing's own tint: multiplying by the texture again darkens the picture.
	float d = distance(UV, vec2(0.5));
	float l = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	COLOR.rgb = mix(COLOR.rgb, vec3(l * 0.6), grey);
	COLOR.a *= 1.0 - smoothstep(0.5 - feather, 0.5, d);
}
