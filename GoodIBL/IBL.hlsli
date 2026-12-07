// Live importance-sampled IBL against an equirect HDR environment map (no prefilter, no mips).
// Surfels are sparse so a few dozen taps per evaluation is cheap.
//
// Convention: evalIBLDiffuse returns *pre-albedo* light, matching the point-light path
// (ShadeSurfels writes albedo-free diffuse light; ReconstructSplats multiplies by splat albedo).

#ifndef IBL_HLSLI
#define IBL_HLSLI

#ifndef PI
#define PI 3.14159265359f
#endif
#define IBL_INV_PI 0.31830988618f
#define IBL_INV_2PI 0.15915494309f

#include "SH.hlsli"   // evalSHIrradiance, for the prefiltered diffuse path

float2 equirectUV(float3 dir, float rotationY)
{
    float3 d = normalize(dir);
    float phi = atan2(d.z, d.x) + rotationY;
    float theta = acos(clamp(d.y, -1.0f, 1.0f));
    return float2(phi * IBL_INV_2PI + 0.5f, theta * IBL_INV_PI);
}

// Inverse of equirectUV at rotationY = 0: equirect UV -> world direction (y-up).
// Used by the prefilter pass to map each output texel to its reflection direction.
float3 equirectDir(float2 uv)
{
    float phi   = (uv.x - 0.5f) * (2.0f * PI);
    float theta = uv.y * PI;
    float sinTheta = sin(theta);
    return float3(sinTheta * cos(phi), cos(theta), sinTheta * sin(phi));
}

float3 sampleEnv(Texture2D<float4> envTex, SamplerState samp, float3 dir, float rotationY, float intensity)
{
    return envTex.SampleLevel(samp, equirectUV(dir, rotationY), 0).rgb * intensity;
}

// Same, but at an explicit (possibly fractional) mip. Requires EnvTexture to have a
// mip chain and EnvSampler to use MipLinear filtering, else the LOD is ignored.
float3 sampleEnvLevel(Texture2D<float4> envTex, SamplerState samp, float3 dir, float rotationY, float intensity, float mip)
{
    return envTex.SampleLevel(samp, equirectUV(dir, rotationY), mip).rgb * intensity;
}

// Filtered importance sampling (Colbert/Křivánek, GPU Gems 3). Pick a mip whose texel
// solid angle matches the solid angle a single sample is responsible for, so each tap
// integrates a *cone* of the environment instead of a single texel. This is what stops
// a small bright source (a sun) from aliasing into one ghost per tap.
//   saSample = 1 / (N * pdf)         solid angle of this sample's slice of the lobe
//   saTexel  = 4*pi / (W*H)          mean solid angle of a mip-0 texel (equirect approx;
//                                    ignores the sin(theta) pole warp, which only nudges the LOD)
//   mip      = 0.5 * log2(saSample / saTexel)
float envMipLevel(Texture2D<float4> envTex, float pdf, uint taps)
{
    uint w, h;
    envTex.GetDimensions(w, h);
    float saTexel  = 4.0f * PI / (float(w) * float(h));
    float saSample = 1.0f / (float(max(taps, 1u)) * max(pdf, 1e-6f));
    return max(0.5f * log2(saSample / saTexel), 0.0f);
}

// GGX NDF, needed for the VNDF sample PDF used in mip selection.
float ggxD(float NdotH, float alpha)
{
    float a2 = alpha * alpha;
    float d = NdotH * NdotH * (a2 - 1.0f) + 1.0f;
    return a2 / max(PI * d * d, 1e-9f);
}

float radicalInverse_VdC(uint bits)
{
    bits = (bits << 16u) | (bits >> 16u);
    bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
    bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
    bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
    bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
    return float(bits) * 2.3283064365386963e-10f;
}

float2 hammersley(uint i, uint n)
{
    return float2(float(i) / float(n), radicalInverse_VdC(i));
}

void buildONB(float3 n, out float3 t, out float3 b)
{
    float3 up = abs(n.y) < 0.999f ? float3(0, 1, 0) : float3(1, 0, 0);
    t = normalize(cross(up, n));
    b = cross(n, t);
}

float3 cosineSampleHemisphere(float2 xi, float3 n)
{
    float r = sqrt(xi.x);
    float phi = 2.0f * PI * xi.y;
    float3 local = float3(r * cos(phi), sqrt(max(1.0f - xi.x, 0.0f)), r * sin(phi));
    float3 t, b;
    buildONB(n, t, b);
    return normalize(local.x * t + local.y * n + local.z * b);
}

// GGX VNDF sampling (Heitz 2018). Returns half vector H in world space.
float3 importanceSampleGGX_VNDF(float2 xi, float3 v, float alpha, float3 n)
{
    float3 t, b;
    buildONB(n, t, b);
    float3 vLocal = float3(dot(v, t), abs(dot(v, n)), dot(v, b));
    float3 vh = normalize(float3(alpha * vLocal.x, vLocal.y, alpha * vLocal.z));

    float lensq = vh.x * vh.x + vh.z * vh.z;
    float3 t1 = lensq > 0.0f ? float3(-vh.z, 0.0f, vh.x) * rsqrt(lensq) : float3(1, 0, 0);
    float3 t2 = cross(vh, t1);

    float r = sqrt(xi.x);
    float phi = 2.0f * PI * xi.y;
    float p1 = r * cos(phi);
    float p2 = r * sin(phi);
    float s = 0.5f * (1.0f + vh.y);
    p2 = (1.0f - s) * sqrt(max(1.0f - p1 * p1, 0.0f)) + s * p2;

    float3 nh = p1 * t1 + p2 * t2 + sqrt(max(1.0f - p1 * p1 - p2 * p2, 0.0f)) * vh;
    float3 hLocal = normalize(float3(alpha * nh.x, nh.y, alpha * nh.z));
    return normalize(hLocal.x * t + hLocal.y * n + hLocal.z * b);
}

float3 fresnelSchlickIBL(float cosTheta, float3 F0)
{
    return F0 + (1.0f - F0) * pow(clamp(1.0f - cosTheta, 0.0f, 1.0f), 5.0f);
}

// Roughness-aware Schlick (Lazarov/Karis). Used to derive kD for IBL diffuse so
// rough surfaces don't fully kill diffuse at grazing.
float3 fresnelSchlickRoughness(float cosTheta, float3 F0, float roughness)
{
    float3 oneMinusR = float3(1.0f - roughness, 1.0f - roughness, 1.0f - roughness);
    return F0 + (max(oneMinusR, F0) - F0) * pow(clamp(1.0f - cosTheta, 0.0f, 1.0f), 5.0f);
}

float smithG1_GGX(float NdotX, float alpha)
{
    float a2 = alpha * alpha;
    float denom = NdotX + sqrt(a2 + (1.0f - a2) * NdotX * NdotX);
    return 2.0f * NdotX / max(denom, 1e-6f);
}

// Analytic split-sum BRDF integral (Karis "mobile" approximation, SIGGRAPH 2014).
// Returns (scale, bias) so specular = prefilteredColor * (F0 * scale + bias).
// Replaces a precomputed BRDF LUT texture — accurate enough here and one fewer pass.
float2 EnvBRDFApprox(float NdotV, float roughness)
{
    const float4 c0 = float4(-1.0f, -0.0275f, -0.572f, 0.022f);
    const float4 c1 = float4(1.0f, 0.0425f, 1.04f, -0.04f);
    float4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28f * NdotV)) * r.x + r.y;
    return float2(-1.04f, 1.04f) * a004 + r.zw;
}



// Prefiltered diffuse: evaluate the SH-9 irradiance projected by EnvProjectSH.
// Zero variance (no Monte Carlo), so the beams/horizon-ring artifacts of the old
// per-surfel cosine integrator are gone. shBuf holds 9 world-space radiance
// projections L_lm; evalSHIrradiance folds in the cosine-lobe + 1/pi Lambert
// factors and returns *pre-albedo diffuse light* (albedo applied at reconstruct).
//   - n is faced toward the viewer (3DGS normals are arbitrarily oriented).
//   - EnvIntensity and (1-metallic) applied here, matching the old contract.
// rotationY is already folded into the coefficients at projection, so it is not
// needed here.
float3 evalIBLDiffuse(StructuredBuffer<float4> shBuf, float3 n, float3 v, float metallic, float intensity)
{
    float3 nFace = dot(n, v) < 0.0f ? -n : n;

    float3 coeffs[9];
    [unroll]
    for (uint i = 0; i < 9; ++i)
        coeffs[i] = shBuf[i].rgb;
        
    // Hanning window (w = 2.5) suppresses Gibbs ringing from bright sun spikes
    const float w1 = 0.809017f; // cos(pi / 5)
    const float w2 = 0.309017f; // cos(2*pi / 5)

    coeffs[1] *= w1; coeffs[2] *= w1; coeffs[3] *= w1;
    coeffs[4] *= w2; coeffs[5] *= w2; coeffs[6] *= w2; 
    coeffs[7] *= w2; coeffs[8] *= w2;

    float3 irradiance = evalSHIrradiance(coeffs, nFace);
    return irradiance * intensity * (1.0f - metallic);
}

// Prefiltered specular: split-sum lookup (Karis 2013). The GGX convolution was
// precomputed per-roughness into PrefilteredEnv's mip chain (EnvPrefilterSpecular),
// so this is one trilinear tap + an analytic EnvBRDF term — no Monte Carlo, hence
// no noise and no equirect horizon ring. mip m <-> roughness m/(mipCount-1), so
// roughness maps to mip = roughness*(mipCount-1); hardware trilinear interpolates
// between the two bracketing roughness levels.
//   - EnvRotationY is applied HERE (the prefilter baked unrotated), matching skybox.
//   - EnvIntensity multiplies the sampled radiance, matching sampleEnvLevel.
float3 evalIBLSpecular(
    Texture2D<float4> prefiltered, SamplerState samp,
    float3 n, float3 v, float3 albedo, float metallic, float roughness,
    uint mipCount, float rotationY, float intensity)
{
    float3 nFace = dot(n, v) < 0.0f ? -n : n;
    float NdotV = saturate(dot(nFace, v));
    float3 F0 = lerp(float3(0.04f, 0.04f, 0.04f), albedo, metallic);

    // Reflect the view vector about the (viewer-faced) normal to get the lobe axis.
    float3 R = reflect(-v, nFace);

    float mip = roughness * float(max(mipCount, 1u) - 1u);
    float3 preColor = prefiltered.SampleLevel(samp, equirectUV(R, rotationY), mip).rgb * intensity;

    float2 ab = EnvBRDFApprox(NdotV, roughness);
    return preColor * (F0 * ab.x + ab.y);
}

#endif // IBL_HLSLI
