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
        float4 params;   // x style, y gauge fraction, z ring width in points, w 1 hovered + 2 still being scanned
        float4 extra;    // x how wavy the rim is, 0...1
    };

    struct Uniforms {
        float2 viewport; // points
        float2 origin;   // points, centre of the level circle
        float scale;     // points per level unit
        float pixels;    // pixels per point
        float time;      // seconds, for the pulse of folders still being scanned
        float unused;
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
    };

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
        return out;
    }

    fragment float4 bubble_fragment(Fragment in [[stage_in]], constant Uniforms &uniforms [[buffer(1)]]) {
        float edge = in.radius;
        if (in.wobble > 0.0) {
            // water: the rim waves around the circle and never stands still
            float angle = atan2(in.local.y, in.local.x);
            edge *= 1.0 + in.wobble * (0.035 * sin(angle * 5.0 + uniforms.time * 7.0)
                + 0.022 * sin(angle * 9.0 - uniforms.time * 5.0) + 0.012 * sin(angle * 14.0 + uniforms.time * 11.0));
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
        float ringAmount = band * ring.a;
        float3 color = mix(fill.rgb, ring.rgb, ringAmount);
        float alpha = mix(fill.a, 1.0, ringAmount) * disc * in.alpha;
        return float4(color * alpha, alpha);
    }
    """
}
