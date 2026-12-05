/// The one shader of the app, compiled at launch (`swift build` does not compile .metal files).
/// Every bubble is a quad; the fragment stage draws the disc, its ring and the pattern from the distance to the edge
enum Shaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Instance {
        float2 center;   // level units: the level circle has radius 1 around (0, 0)
        float radius;
        float alpha;
        float4 color;    // fill
        float4 ring;     // ring color
        float4 params;   // x style, y gauge fraction, z ring width in points,
                         // w 1 hovered + 2 still being scanned + 4 selected + 8 partly selected + 16 keyboard focus
        float4 extra;    // x how wavy the rim is, 0...1; y how far the selection ring has come, 0...1
    };


    struct Uniforms {
        float2 viewport; // points
        float2 origin;   // points, centre of the level circle
        float scale;     // points per level unit
        float pixels;    // pixels per point
        float time;      // seconds, for the pulse of folders still being scanned
        float unused;
        float4 accent;   // selection
        float4 focus;    // keyboard focus ring
    };

    struct Fragment {
        float4 position [[position]];
        float2 local;
        float radius;
        float alpha;
        float4 color;
        float4 ring;
        float4 params;
        float wobble;
        float select;
    };

    struct Blob {
        float2 center;   // level units
        float radius;
        float wobble;
        float4 color;
    };

    struct WaterUniforms {
        int count;
        float blend;     // reach of the smooth union, level units
        float2 unused;
    };

    struct WaterFragment {
        float4 position [[position]];
    };

    static float waves(float2 local, float time) {
        float angle = atan2(local.y, local.x);
        return 0.035 * sin(angle * 5.0 + time * 7.0) + 0.022 * sin(angle * 9.0 - time * 5.0)
            + 0.012 * sin(angle * 14.0 + time * 11.0);
    }

    vertex WaterFragment water_vertex(uint vertexID [[vertex_id]]) {
        // one triangle that covers the window
        WaterFragment out;
        out.position = float4(float(vertexID == 1) * 4.0 - 1.0, float(vertexID == 2) * 4.0 - 1.0, 0.0, 1.0);
        return out;
    }

    // The water of a splash: every blob is a circle given by its distance field, joined by a smooth minimum, so two
    // bodies that come close grow a bridge and a body that leaves pinches off. The color follows the nearest body
    fragment float4 water_fragment(WaterFragment in [[stage_in]], constant Uniforms &uniforms [[buffer(1)]],
                                   const device Blob *blobs [[buffer(2)]], constant WaterUniforms &water [[buffer(3)]]) {
        float2 point = (in.position.xy / uniforms.pixels - uniforms.origin) / uniforms.scale;
        float reach = max(water.blend, 0.0001);
        float distance = 1000.0;
        float4 color = float4(0.0);
        for (int index = 0; index < water.count; index++) {
            Blob blob = blobs[index];
            float2 local = point - blob.center;
            float radius = blob.radius;
            if (blob.wobble > 0.0) { radius *= 1.0 + blob.wobble * waves(local, uniforms.time); }
            float own = length(local) - radius;
            if (index == 0) {
                distance = own;
                color = blob.color;
                continue;
            }
            float share = clamp(0.5 + 0.5 * (distance - own) / reach, 0.0, 1.0);
            distance = mix(distance, own, share) - reach * share * (1.0 - share);
            color = mix(color, blob.color, share);
        }
        float cover = clamp(0.5 - distance * uniforms.scale * uniforms.pixels, 0.0, 1.0);
        if (cover <= 0.0) { discard_fragment(); }
        float alpha = color.a * cover;
        return float4(color.rgb * alpha, alpha);
    }

    vertex Fragment bubble_vertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                  const device Instance *instances [[buffer(0)]],
                                  constant Uniforms &uniforms [[buffer(1)]]) {
        Instance instance = instances[instanceID];
        float2 corner = float2((vertexID & 1) ? 1.0 : -1.0, (vertexID & 2) ? 1.0 : -1.0);
        // the bubble under the pointer lifts a little: params.y carries how far the hover has come (0...1)
        float lift = int(instance.params.x + 0.5) == 4 ? 0.0 : instance.params.y;
        float radius = instance.radius * uniforms.scale * (1.0 + 0.03 * lift);
        float2 center = uniforms.origin + instance.center * uniforms.scale;
        float2 local = corner * (radius * (1.0 + 0.08 * instance.extra.x) + 1.5);
        float2 point = center + local;
        Fragment out;
        out.position = float4(point.x / uniforms.viewport.x * 2.0 - 1.0, 1.0 - point.y / uniforms.viewport.y * 2.0, 0.0, 1.0);
        out.local = local;
        out.radius = radius;
        out.alpha = instance.alpha;
        out.color = instance.color;
        out.ring = instance.ring;
        out.params = instance.params;
        out.wobble = instance.extra.x;
        out.select = instance.extra.y;
        return out;
    }

    fragment float4 bubble_fragment(Fragment in [[stage_in]], constant Uniforms &uniforms [[buffer(1)]]) {
        float edge = in.radius;
        if (in.wobble > 0.0) {
            // water: the rim waves around the circle and never stands still
            edge *= 1.0 + in.wobble * waves(in.local, uniforms.time);
        }
        float distance = length(in.local) - edge;
        float disc = clamp(0.5 - distance * uniforms.pixels, 0.0, 1.0);
        if (disc <= 0.0) { discard_fragment(); }
        int style = int(in.params.x + 0.5);
        int marks = int(in.params.w + 0.5);
        float hovered = style == 4 ? float(marks & 1) : in.params.y;
        // a folder the scan is still reading breathes: its ring gets wider and brighter and back
        float pulse = (marks & 2) != 0 ? 0.5 + 0.5 * sin(uniforms.time * 4.0) : 0.0;
        float width = min(in.params.z * (1.0 + 2.0 * pulse), in.radius * 0.5);
        // 1 inside a band of `width` along the edge
        float band = clamp(0.5 + (distance + width) * uniforms.pixels, 0.0, 1.0);
        float4 fill = in.color;
        float4 ring = in.ring;
        if (style == 2) {
            // merged bubble: dashed ring
            float angle = atan2(in.local.y, in.local.x) / 6.2831853;
            float dashes = max(8.0, floor(in.radius * 6.2831853 / 9.0));
            ring.a *= step(0.5, fract(angle * dashes));
        } else if (style == 3) {
            // not readable: hatching
            fill.a *= mix(0.45, 1.0, step(0.5, fract((in.local.x + in.local.y) / 7.0)));
        } else if (style == 4) {
            // disk gauge: a track and an arc that starts at the top and runs clockwise
            float turn = fract(atan2(in.local.x, -in.local.y) / 6.2831853 + 1.0);
            ring.a *= turn <= in.params.y ? 1.0 : 0.16;
        }
        ring.rgb = mix(ring.rgb, float3(1.0), min(hovered * 0.45 + pulse * 0.45, 0.8));
        if (style != 4 && style != 1) { fill.rgb = mix(fill.rgb, float3(1.0), hovered * 0.10); }
        ring.a = mix(ring.a, 1.0, pulse * 0.5);
        // selected: tinted with the accent color
        if ((marks & 4) != 0) { fill.rgb = mix(fill.rgb, uniforms.accent.rgb, 0.3 * in.select); }
        float ringAmount = band * ring.a;
        float3 color = mix(fill.rgb, ring.rgb, ringAmount);
        float cover = mix(fill.a, 1.0, ringAmount);
        if ((marks & 12) != 0) {
            // selected: a solid accent ring; partly selected: the same ring dashed
            // the ring comes in from the edge: it starts wide and faint and settles
            float wide = min(3.0 + 5.0 * (1.0 - in.select), in.radius * 0.5);
            float chosen = clamp(0.5 + (distance + wide) * uniforms.pixels, 0.0, 1.0) * in.select;
            if ((marks & 8) != 0) {
                float angle = atan2(in.local.y, in.local.x) / 6.2831853;
                float dashes = max(6.0, floor(in.radius * 6.2831853 / 14.0));
                chosen *= step(0.5, fract(angle * dashes));
            }
            color = mix(color, uniforms.accent.rgb, chosen);
            cover = mix(cover, 1.0, chosen);
        }
        if ((marks & 32) != 0 && in.radius > 14.0) {
            // a twin somewhere on the disk: a second thin edge a little inside the first
            float twin = clamp(0.5 + (distance + 6.5) * uniforms.pixels, 0.0, 1.0) - clamp(0.5 + (distance + 5.0) * uniforms.pixels, 0.0, 1.0);
            color = mix(color, ring.rgb, twin * 0.85);
        }
        if ((marks & 16) != 0) {
            // keyboard focus: a second ring a little inside the edge, on the edge for tiny bubbles
            float inset = in.radius > 12.0 ? 4.5 : 0.0;
            float focused = clamp(0.5 + (distance + inset + 2.0) * uniforms.pixels, 0.0, 1.0);
            if (inset > 0.0) { focused -= clamp(0.5 + (distance + inset) * uniforms.pixels, 0.0, 1.0); }
            color = mix(color, uniforms.focus.rgb, focused);
            cover = mix(cover, 1.0, focused);
        }
        float alpha = cover * disc * in.alpha;
        return float4(color * alpha, alpha);
    }
    """
}
