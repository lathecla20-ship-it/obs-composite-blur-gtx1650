#include "dual_kawase.h"

void set_dual_kawase_blur_types(obs_properties_t *props)
{
	obs_property_t *p = obs_properties_get(props, "blur_type");
	obs_property_list_clear(p);
	obs_property_list_add_int(p, obs_module_text(TYPE_AREA_LABEL),
				  TYPE_AREA);
}

void dual_kawase_setup_callbacks(composite_blur_filter_data_t *data)
{
	data->video_render = render_video_dual_kawase;
	data->load_effect = load_effect_dual_kawase;
	data->update = NULL;
}

void render_video_dual_kawase(composite_blur_filter_data_t *data)
{
	dual_kawase_blur(data);
}

void render_video_dual_kawase_io(composite_blur_filter_data_t *data,
				 gs_texrender_t *input, gs_texrender_t *output)
{
	gs_texrender_t *tmp = data->input_texrender;
	data->input_texrender = input;
	input = tmp;

	tmp = data->output_texrender;
	data->output_texrender = output;
	output = tmp;

	dual_kawase_blur(data);

	tmp = data->input_texrender;
	data->input_texrender = input;
	input = tmp;

	tmp = data->output_texrender;
	data->output_texrender = output;
	output = tmp;
}

void load_effect_dual_kawase(composite_blur_filter_data_t *filter)
{
	load_dual_kawase_down_sample_effect(filter);
	load_dual_kawase_up_sample_effect(filter);
}

gs_texture_t *down_sample(composite_blur_filter_data_t *data,
			  gs_texture_t *input_texture, int divisor, float ratio)
{
	gs_effect_t *effect_down = data->effect_2;
	if (!effect_down || !input_texture || divisor < 1) {
		return input_texture;
	}
	// Swap renderers
	gs_texrender_t *tmp = data->render;
	data->render = data->render2;
	data->render2 = tmp;

	data->render = create_or_reset_texrender(data->render);

	uint32_t w = data->width / (uint32_t)divisor;
	uint32_t h = data->height / (uint32_t)divisor;
	if (w < 1)
		w = 1;
	if (h < 1)
		h = 1;

	gs_eparam_t *image = data->param_kawase_down_image
				     ? data->param_kawase_down_image
				     : gs_effect_get_param_by_name(effect_down,
								   "image");
	gs_effect_set_texture(image, input_texture);

	gs_eparam_t *texel_step =
		data->param_kawase_down_texel_step
			? data->param_kawase_down_texel_step
			: gs_effect_get_param_by_name(effect_down,
						      "texel_step");
	struct vec2 texel_step_size;

	texel_step_size.x = ratio / (float)w;
	texel_step_size.y = ratio / (float)h;
	gs_effect_set_vec2(texel_step, &texel_step_size);

	if (gs_texrender_begin(data->render, w, h)) {
		gs_ortho(0.0f, (float)w, 0.0f, (float)h, -100.0f, 100.0f);
		while (gs_effect_loop(effect_down, "Draw"))
			gs_draw_sprite(input_texture, 0, w, h);
		gs_texrender_end(data->render);
	}
	return gs_texrender_get_texture(data->render);
}

gs_texture_t *up_sample(composite_blur_filter_data_t *data,
			gs_texture_t *input_texture, int divisor, float ratio)
{
	gs_effect_t *effect_up = data->effect;
	if (!effect_up || !input_texture || divisor < 1) {
		return input_texture;
	}
	// Swap renderers
	gs_texrender_t *tmp = data->render;
	data->render = data->render2;
	data->render2 = tmp;

	data->render = create_or_reset_texrender(data->render);

	uint32_t start_w = gs_texture_get_width(input_texture);
	uint32_t start_h = gs_texture_get_height(input_texture);
	if (start_w < 1)
		start_w = 1;
	if (start_h < 1)
		start_h = 1;

	uint32_t w = data->width / (uint32_t)divisor;
	uint32_t h = data->height / (uint32_t)divisor;
	if (w < 1)
		w = 1;
	if (h < 1)
		h = 1;

	gs_eparam_t *image = data->param_kawase_up_image
				     ? data->param_kawase_up_image
				     : gs_effect_get_param_by_name(effect_up,
								   "image");
	gs_effect_set_texture(image, input_texture);

	gs_eparam_t *texel_step =
		data->param_kawase_up_texel_step
			? data->param_kawase_up_texel_step
			: gs_effect_get_param_by_name(effect_up, "texel_step");
	struct vec2 texel_step_size;
	texel_step_size.x = ratio / (float)start_w;
	texel_step_size.y = ratio / (float)start_h;
	gs_effect_set_vec2(texel_step, &texel_step_size);

	if (gs_texrender_begin(data->render, w, h)) {
		gs_ortho(0.0f, (float)w, 0.0f, (float)h, -100.0f, 100.0f);
		while (gs_effect_loop(effect_up, "Draw"))
			gs_draw_sprite(input_texture, 0, w, h);
		gs_texrender_end(data->render);
	}
	return gs_texrender_get_texture(data->render);
}

gs_texture_t *mix_textures(composite_blur_filter_data_t *data,
			   gs_texture_t *base, gs_texture_t *residual,
			   float ratio)
{
	gs_effect_t *effect = data->mix_effect;
	if (!effect || !base || !residual) {
		return base ? base : residual;
	}
	// Swap renderers
	gs_texrender_t *tmp = data->render;
	data->render = data->render2;
	data->render2 = tmp;

	data->render = create_or_reset_texrender(data->render);

	uint32_t w = gs_texture_get_width(base);
	uint32_t h = gs_texture_get_height(base);
	if (w < 1 || h < 1) {
		return base;
	}

	gs_eparam_t *image =
		data->param_mix_image
			? data->param_mix_image
			: gs_effect_get_param_by_name(effect, "image");
	gs_effect_set_texture(image, base);

	gs_eparam_t *image2 =
		data->param_mix_image2
			? data->param_mix_image2
			: gs_effect_get_param_by_name(effect, "image2");
	gs_effect_set_texture(image2, residual);

	gs_eparam_t *ratio_param =
		data->param_mix_ratio
			? data->param_mix_ratio
			: gs_effect_get_param_by_name(effect, "ratio");
	gs_effect_set_float(ratio_param, ratio);

	if (gs_texrender_begin(data->render, w, h)) {
		gs_ortho(0.0f, (float)w, 0.0f, (float)h, -100.0f, 100.0f);
		while (gs_effect_loop(effect, "Draw"))
			gs_draw_sprite(base, 0, w, h);
		gs_texrender_end(data->render);
	}
	return gs_texrender_get_texture(data->render);
}

static void dual_kawase_blur(composite_blur_filter_data_t *data)
{
	gs_texture_t *texture = gs_texrender_get_texture(data->input_texrender);
	float kawase_passes = data->kawase_passes;

	float f = 0.0f;
	obs_source_t *filter_to = NULL;
	if (move_get_transition_filter)
		f = move_get_transition_filter(data->context, &filter_to);
	if (f > 0.0f) {
		if (filter_to) {
			composite_blur_filter_data_t *data_to =
				obs_obj_get_data(filter_to);
			if (data_to &&
			    data_to->blur_algorithm == data->blur_algorithm) {
				kawase_passes =
					data->kawase_passes * (1.0f - f) +
					data_to->kawase_passes * f;
			} else if (f > 0.5f) {
				kawase_passes *= 1.0f - (f - 0.5f) * 2.0f;
			} else {
				kawase_passes *= 1.0f - f * 2.0f;
			}
		} else {
			kawase_passes *= 1.0f - f;
		}
	}

	// Enforce configurable safe limits when running Dual Kawase directly
	if (data->blur_algorithm == ALGO_DUAL_KAWASE) {
		if (data->max_blur_radius > 0.0f &&
		    kawase_passes > data->max_blur_radius) {
			kawase_passes = data->max_blur_radius;
		}
	}

	if (kawase_passes <= 0.01f) {
		data->output_texrender =
			create_or_reset_texrender(data->output_texrender);
		if (texture) {
			texrender_set_texture(texture, data->output_texrender);
		}
		return;
	}
	gs_effect_t *effect_up = data->effect;
	gs_effect_t *effect_down = data->effect_2;

	if (!effect_down || !effect_up || !texture) {
		return;
	}

	texture = blend_composite(texture, data);
	set_blending_parameters();

	// Limit pyramid depth to configured safe max passes
	int max_depth = data->max_kawase_passes > 0 ? data->max_kawase_passes
						    : DEFAULT_MAX_KAWASE_PASSES;
	int depth_count = 0;
	int last_pass = 0;

	// Down Sampling Loop
	for (int i = 2; i <= kawase_passes && depth_count < max_depth; i *= 2) {
		if ((data->width / (uint32_t)i) < 1 ||
		    (data->height / (uint32_t)i) < 1) {
			break;
		}
		texture = down_sample(data, texture, i, 1.0f);
		last_pass = i;
		depth_count++;
	}

	if (last_pass == 0) {
		gs_texrender_t *tmp = data->render;
		data->render = data->input_texrender;
		data->input_texrender = tmp;
	}

	float residual = last_pass > 0 ? kawase_passes - (float)last_pass
				       : kawase_passes;
	last_pass = last_pass > 0 ? last_pass : 1;

	// Only perform residual interpolation if we haven't hit the safe pass cap
	if (residual > 0.0f && depth_count < max_depth &&
	    (data->width / (uint32_t)(last_pass * 2)) >= 1 &&
	    (data->height / (uint32_t)(last_pass * 2)) >= 1) {
		int next_pass = last_pass * 2;
		float ratio = residual / (float)(next_pass - last_pass);

		// Downsample one more step
		texture = down_sample(data, texture, next_pass, 1.0f);
		// Preserve end-of-downsample renderer in persistent kawase_residual_render
		// to eliminate per-frame GPU texture allocation and destruction.
		gs_texrender_t *swap_tmp = data->kawase_residual_render;
		data->kawase_residual_render = data->render2;
		data->render2 = swap_tmp;

		// Upsample one more step
		texture = up_sample(data, texture, last_pass, 1.0f);
		gs_texture_t *base =
			gs_texrender_get_texture(data->kawase_residual_render);
		// Mix the end of the downsample loop with additional step.
		// Use the residual ratio for mixing.
		if (base && texture) {
			texture = mix_textures(data, base, texture, ratio);
		}
	}
	// Upsample Loop
	for (int i = last_pass / 2; i >= 1; i /= 2) {
		texture = up_sample(data, texture, i, 1.0f);
	}

	gs_blend_state_pop();

	// Swap resulting frame into output_texrender (zero copy)
	gs_texrender_t *tmp = data->render;
	data->render = data->output_texrender;
	data->output_texrender = tmp;
}

static void
load_dual_kawase_down_sample_effect(composite_blur_filter_data_t *filter)
{
	if (filter->effect_2 != NULL) {
		obs_enter_graphics();
		gs_effect_destroy(filter->effect_2);
		filter->effect_2 = NULL;
		obs_leave_graphics();
	}
	filter->param_kawase_down_image = NULL;
	filter->param_kawase_down_texel_step = NULL;

	const char *effect_file_path =
		"/shaders/dual_kawase_down_sample.effect";
	filter->effect_2 =
		load_shader_effect(filter->effect_2, effect_file_path);
	if (filter->effect_2) {
		size_t effect_count =
			gs_effect_get_num_params(filter->effect_2);
		for (size_t effect_index = 0; effect_index < effect_count;
		     effect_index++) {
			gs_eparam_t *param = gs_effect_get_param_by_idx(
				filter->effect_2, effect_index);
			struct gs_effect_param_info info;
			gs_effect_get_param_info(param, &info);
			if (strcmp(info.name, "uv_size") == 0) {
				filter->param_uv_size = param;
			} else if (strcmp(info.name, "image") == 0) {
				filter->param_kawase_down_image = param;
			} else if (strcmp(info.name, "texel_step") == 0) {
				filter->param_kawase_down_texel_step = param;
			}
		}
	}
}

static void
load_dual_kawase_up_sample_effect(composite_blur_filter_data_t *filter)
{
	if (filter->effect != NULL) {
		obs_enter_graphics();
		gs_effect_destroy(filter->effect);
		filter->effect = NULL;
		obs_leave_graphics();
	}
	filter->param_kawase_up_image = NULL;
	filter->param_kawase_up_texel_step = NULL;

	const char *effect_file_path = "/shaders/dual_kawase_up_sample.effect";
	filter->effect = load_shader_effect(filter->effect, effect_file_path);
	if (filter->effect) {
		size_t effect_count = gs_effect_get_num_params(filter->effect);
		for (size_t effect_index = 0; effect_index < effect_count;
		     effect_index++) {
			gs_eparam_t *param = gs_effect_get_param_by_idx(
				filter->effect, effect_index);
			struct gs_effect_param_info info;
			gs_effect_get_param_info(param, &info);
			if (strcmp(info.name, "uv_size") == 0) {
				filter->param_uv_size = param;
			} else if (strcmp(info.name, "image") == 0) {
				filter->param_kawase_up_image = param;
			} else if (strcmp(info.name, "texel_step") == 0) {
				filter->param_kawase_up_texel_step = param;
			}
		}
	}
}
