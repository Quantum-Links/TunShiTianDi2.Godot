shader_type canvas_item;
render_mode unshaded;


uniform sampler2D costume : source_color, filter_nearest, repeat_disable;
uniform sampler2D silhouette : filter_linear, repeat_disable;
uniform float fire_light = 0.;
uniform float wind_light = 0.;
uniform float facing;
uniform int pose;
uniform sampler2D attack_sheet : source_color, filter_nearest, repeat_disable;
uniform ivec2 swing = ivec2(-1, -1);
uniform float swing_facing = 1.0;
uniform vec4 swing_outline : source_color = vec4(0.0);

// 和地图人物一样将脚点对齐屏幕像素。四个顶点平移相同距离，避免半像素
// 阵位使相邻的原图像素在四倍显示时交替占用三列和五列。
void vertex() {
	highp mat4 screen = CANVAS_MATRIX * MODEL_MATRIX;
	highp mat2 basis = mat2(screen);
	highp vec2 heel = screen[3].xy + basis * vec2(84., swing.x >= 0 ? 99. : 54.);
	VERTEX += inverse(basis) * (floor(heel + .5) - heel);
}

vec4 attack_at(vec2 foot) {
	ivec2 p=ivec2(floor(foot*vec2(swing_facing,1.)+vec2(24.,32.)));
	if(p.x<0 || p.x>=48 || p.y<0 || p.y>=32) return vec4(0.);
	return texelFetch(attack_sheet,swing+p,0);
}

// 与 ActorOutline.prepare 相同，八邻域围一格。逐点通过 attack_at 检查
// 48×32 帧边界，伸出画格的枪尖和刀背也不会取到隔壁的透明度。
vec4 swing_color(vec2 foot) {
	vec4 pixel = attack_at(foot);
	if (pixel.a == 0. && swing_outline.a > 0.) {
		for (int y=-1; y<=1; y++) {
			for (int x=-1; x<=1; x++) {
				if (attack_at(foot + vec2(float(x),float(y))).a > 0.) {
					return swing_outline;
				}
			}
		}
	}
	return pixel;
}

// 边缘光只用当前原帧的 alpha。18 像素帧在四周各有一个透明像素，不串到相邻帧。
float mask_at(vec2 p) {
	vec2 local = clamp(p, vec2(0.5), vec2(17.5));
	return texture(silhouette, (local + vec2(float(pose * 18),0.0)) / vec2(textureSize(silhouette,0))).a;
}

void fragment() {
	// 画格内部按原图像素取样，屏幕倍率由人物节点控制。
	float top_edge=swing.x>=0 ? 33. : 18.;
	vec2 foot = UV * vec2(56.,top_edge+14.) - vec2(28.,top_edge);
	ivec2 q = ivec2(floor(foot * vec2(facing,1.0) + vec2(9.,17.)));
	vec4 ink = vec4(0.0);
	if (swing.x>=0) {
		ink=swing_color(foot);
	} else if (q.x>=0 && q.x<18 && q.y>=0 && q.y<18) {
		ivec2 at = q + ivec2(18 * pose,0);
		ink = texelFetch(costume,at,0);
	}
	// 背火只照到原帧朝上的可见像素，不污染移动与出招帧的外描边。
	if ((fire_light>0. || wind_light>0.) && ink.a>0. && dot(ink.rgb,vec3(1.))>.93) {
		float rim;
		if(swing.x>=0) rim=1.-attack_at(foot-vec2(0.,1.)).a;
		else rim=1.-mask_at(vec2(q)+vec2(.5,-.5));
		ink.rgb*=mix(vec3(1.),vec3(1.07,.91,.84),fire_light);
		ink.rgb+=vec3(.38,.18,.048)*rim*fire_light;
		ink.rgb+=vec3(.08,.20,.29)*rim*wind_light;
	}
	COLOR=ink;
}
