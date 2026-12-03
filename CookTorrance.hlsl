#ifndef PI
    #define PI 3.14159265359f
#endif

#ifndef COOK_TORRANCE_INCLUDED
#define COOK_TORRANCE_INCLUDED
struct LightingResult
{
    float3 diffuse; // multiply by albedo to get final contribution
    float3 specular; // already includes metallic albedo via F0
    LightingResult operator +(LightingResult other) {
        LightingResult val = { diffuse + other.diffuse, specular + other.specular };
        return val;
    }
};

float smax(float x, float y)
{
    float L = 0.08;
    return max(x, y) + (max(L - abs(x - y), 0) * max(L - abs(x - y), 0)) / (4 * L);
}

float3 smax(float3 a, float3 b)
{
    return float3(smax(a.x, b.x), smax(a.y, b.y), smax(a.z, b.z));
}

float smin(float x, float y)
{
    float L = 0.08;
    return min(x, y) - (max(L - abs(x - y), 0) * max(L - abs(x - y), 0)) / (4 * L);
}

float3 smin(float3 a, float3 b)
{
    return float3(smin(a.x, b.x), smin(a.y, b.y), smin(a.z, b.z));
}

float sclamp(float value, float min, float max)
{
    return smax(smin(value, max), min);
}
float3 snormalize(float3 value)
{
    return value * rsqrt(smax(dot(value, value), 1e-4));
}

//float3 fresnelSchlick(float cosTheta, float3 F0)
//{
//    return F0 + (1.0f - F0) * pow(clamp(1.0f - cosTheta, 0.0f, 1.0f), 5.0f);
//}
float3 fresnelSchlick(float cosTheta, float3 F0)
{
    float b = sclamp(1.0f - cosTheta, 0.0f, 1.0f);
    float b2 = b * b;
    float b5 = b2 * b2 * b;
    return F0 + (1.0f - F0) * b5;
}

float DistributionGGX(float3 N, float3 H, float roughness)
{
    float a = smax(roughness * roughness, 0.001f); //clamp roughness to avoid infinite NDF values.
    float a2 = a * a;
    float NdotH = dot(N, H);
    float NdotH2 = NdotH * NdotH;
    float num = a2;
    float denom = (NdotH2 * (a2 - 1.0f) + 1.0f);
    denom = PI * denom * denom;
    return num / denom;
}
float DistributionGGXAniso(float3 N, float3 T, float3 B, float3 H,
                           float alphaT, float alphaB)
{
    float TdotH = dot(T, H);
    float BdotH = dot(B, H);
    float NdotH = dot(N, H);
    float d = TdotH * TdotH / (alphaT * alphaT)
              + BdotH * BdotH / (alphaB * alphaB)
              + NdotH * NdotH;
    return 1.0f / (PI * alphaT * alphaB * d * d);
}


float GeometrySchlickGGX(float NdotV, float roughness)
{
    float r = (roughness + 1.0f);
    float k = (r * r) / 8.0f;
    float num = NdotV;
    float denom = NdotV * (1.0f - k) + k;

    return num / denom;
}

float GeometrySmith(float3 N, float NdotV, float NdotL, float roughness)
{
    float ggx2 = GeometrySchlickGGX(NdotV, roughness);
    float ggx1 = GeometrySchlickGGX(NdotL, roughness);

    return ggx1 * ggx2;
}

float3x3 VVT(float3 v)
{
    return float3x3(v.x * v.x, v.x * v.y, v.x * v.z,
                    v.x * v.y, v.y * v.y, v.y * v.z,
                    v.x * v.z, v.y * v.z, v.z * v.z);
}

//based on frisvads/pixars paper on the ONB. I think the pdf isnt hosted anymore though
void BuildONB(float3 N, out float3 T, out float3 B)
{
    float s = 2.0 * step(0.0, N.z) - 1.0;
    float a = -1.0 / (s + N.z);
    float b = N.x * N.y * a;
    T = float3(1.0 + s * N.x * N.x * a, s * b, -s * N.x);
    B = float3(b, s + N.y * N.y * a, -N.y);
}
float3x3 inv(float3x3 S)
{
    float3 c0 = cross(S[1], S[2]); // adjugate rows
    float3 c1 = cross(S[2], S[0]);
    float3 c2 = cross(S[0], S[1]);
    float det = dot(S[0], c0);
    return transpose(float3x3(c0, c1, c2)) / det;
}

float3x3 BuildSGGX(float3 w1, float3 w2, float3 w3, float3 sigma)
{
    float3 sigma2 = sigma * sigma;
    return sigma2.x * VVT(w1) +
           sigma2.y * VVT(w2) +
           sigma2.z * VVT(w3);
}

//eq 12 from nvidia sggx paper, H = wm
float SGGXNDF(float3x3 S, float3 H) {

    float det = determinant(S);
    float hsh = dot(H, mul(inv(S), H)); // HT * S-1 * H
    return 1.f / (PI * sqrt(det) * hsh * hsh);
}


//super overkill SGGX-filtered aniso :) fun weekend sideproject
float AnisotropicPattern(float3 position, float3 normal, float3 H, float roughness, float anisoStrength, uint anisoTile, float verticalOverlap, float anisoFreq, float txlWorldSize)
{
    float ggx = DistributionGGX(normal, H, roughness);
    if (anisoStrength == 0.f)
        return ggx;
    //flip position so we start from bottom
    float2 pos = 100 - position.xz;
    float step = (float)anisoTile;
    float xStep = step * 1.f;
    float yStep = step * (1.f - max(verticalOverlap, 0));

    // shift the circles up a little so we see the centers
    pos.y -= 0.2f * yStep;

    float row = floor(pos.y / yStep);

    float xOffA = (frac(row * 0.5f) > 0.25f) ? 0.5f * xStep : 0;
    float xOffB = (frac((row + 1) * 0.5f) > 0.25f) ? 0.5f * xStep : 0;
    if (verticalOverlap < 0)
    {
        xOffA = lerp(xOffA, 0, verticalOverlap);
        xOffB = lerp(xOffB, 0, verticalOverlap);
    }

    //xOffA = xOffB = 0;
    // 3 centers can overlap at a time
    float2 centers[3] = {
        float2(round((pos.x - xOffA) / xStep) * xStep + xOffA, (row - 1) * yStep),
        float2(round((pos.x - xOffB) / xStep) * xStep + xOffB, (row)*yStep),
        float2(round((pos.x - xOffA) / xStep) * xStep + xOffA, (row + 1) * yStep)
    };

    float radii[3] = {
        distance(pos, centers[0]),
        distance(pos, centers[1]),
        distance(pos, centers[2])
    };

    float R = 0.5f * step;
    float edge = 0.5f * txlWorldSize;
    float sigma = roughness * roughness;

    // fade to mean aniso as we hit the nyquist limit.
    // gigis iresolution/windowsize goes off the inner gigi window, and does not account for zoom.
    // this means moire caused by screen resolution is difficult to fix. :/
    float nyq = anisoFreq * txlWorldSize / PI;
    float fade = saturate(nyq);

    // get mean aspect ratio for tangent/bitangent roughness
    float sumT = 0.f, sumB = 0.f;
    const int N = 8;
    for (int i = 0; i < N; i++)
    {
        float phase = (i + 0.5f) * (PI / N); // sweep 1 period of sin
        float localAniso = abs(sin(phase));
        float asp2 = 1.f - anisoStrength * localAniso;
        sumT += asp2;
        sumB += 1.f / asp2;
    }
    float meanAspectT = sigma * sqrt(sumT / 8);
    float meanAspectB = sigma * sqrt(sumB / 8);

    float3x3 S = 0;
    float ndf = 0;
    float remainder = 1;

    //blend overlapping circles NDF along edges to avoid aliasing
    for (int c = 0; c < 3; ++c)
    {
        float coverage = smoothstep(R + edge, R - edge, radii[c]);
        float w = coverage * remainder;
        if (w <= 0 || radii[c] < 0.001f) continue;
    
        float2 d = pos - centers[c];
        float2 tangent = float2(-d.y, d.x) / radii[c];
        float3 g = float3(tangent.x, 0.f, tangent.y); // groove in world dir
        float3 T = normalize(g - dot(g, normal) * normal);
        float3 B = cross(normal, T);
        float aniso = sin(radii[c] * anisoFreq);
        float aspect = sqrt(1.0f - anisoStrength * aniso);
        float aspectT = sigma * aspect; // roughness along a groove
        float aspectB = sigma / aspect; // roughness across a groove
        float3x3 Spoint = BuildSGGX(T, B, normal, float3(aspectT, aspectB, 1));
        float3x3 Smean = BuildSGGX(T, B, normal, float3(meanAspectT, meanAspectB, 1));
        //yes i am blending NDFs here and not SGGX values, but it looked better ok ¯\_(ツ)_/¯
        ndf += w * lerp(SGGXNDF(Spoint, H), SGGXNDF(Smean, H), fade);
        remainder *= (1.f - coverage);
    }

    if (remainder > 0)
    {
        float3 T0, B0;
        BuildONB(normal, T0, B0);
        ndf += remainder * SGGXNDF(BuildSGGX(T0, B0, normal, float3(sigma, sigma, 1)), H);
    }
    return ndf;
}

// Sphere area light for the *viewed* shading only, radius driven by the
// LightRadius .gguser variable at the call site. radius=0 == point light; the
// training/OLAT path never calls the helper below, so it stays a true point light.
//
// Sphere area light via representative-point approximation (Karis / UE4).
// Shifts the light toward the closest point on the sphere to the reflection ray
// (widening the specular highlight) and widens roughness, returning an
// energy-normalization scale to apply to the specular result. radius=0 collapses
// exactly to the incoming point light.
void AreaLightSphere(float3 lightPos, float3 viewPos, float3 position, float3 normal,
                     float radius, out float3 outLightPos, inout float roughness,
                     out float specScale)
{
    float3 L = lightPos - position;
    float3 V = snormalize(viewPos - position);
    float3 N = snormalize(normal);
    float3 R = reflect(-V, N);
    float3 centerToRay = dot(L, R) * R - L;
    float3 closest = L + centerToRay * saturate(radius / smax(length(centerToRay), 1e-4f));
    outLightPos = position + closest;

    float dist = smax(length(L), 1e-4f);
    float a  = roughness * roughness;
    float aP = saturate(a + radius / (3.0f * dist));
    specScale = (aP > 1e-6f) ? (a * a) / (aP * aP) : 1.0f; // conserve highlight energy
    roughness = sqrt(aP);
}

LightingResult ComputeLightingFull(float3 lightPos, float3 viewPos, float3 lightColor,
    float lightIntensity, float attenuationScalar,
    float3 position, float3 normal, float3 albedo, float metallic, float roughness,
    float anisotropy, uint anisoTile, float anisoOverlap, float anisoFreq, float txlWorldSize)
{
    LightingResult result;


    result.diffuse = float3(0.f, 0.f, 0.f);
    result.specular = float3(0.f, 0.f, 0.f);
    float3 L = lightPos - position;
    float3 V = viewPos - position;

    normal = snormalize(normal);

    L = snormalize(L);
    V = snormalize(V);
    float NdotL = smax(dot(normal, L), 0.f);
    float NdotV = smax(dot(normal, V), 0.f);

    // float SSS = 0.2f; // HSPLuminance(albedo); //no SSS in the visualization
    // float VdotL = dot(V, L);
    float3 H = snormalize(V + L);
    float HdotV = dot(H, V);

    if (any(isnan(lightPos)) || any(isinf(lightPos)) || any(isnan(viewPos)) || any(isinf(viewPos))) {// || any(isnan(V)) || any(isinf(V)) || any(isnan(lightVector)) || any(isinf(lightVector))) {
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(0.0f, 999.0f, 0.0f);
        return result;
    }
    if (any(isnan(position)) || any(isinf(position))){
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(0.0f, 999.0f, 999.0f);
        return result;
    }
    if (any(isnan(H)) || any(isinf(H)) || isnan(NdotL) || isinf(NdotL) || isnan(NdotV) || isinf(NdotV)) {
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(999.0f, 0.0f, 999.0f);
        return result;
    }

    float3 dl = lightPos - position;

    float attenuation = 1.0f / smax(dot(dl,dl), 1e-6);
    attenuation *= attenuationScalar;
    float3 radiance = lightColor * lightIntensity * attenuation;

    float3 F0 = float3(0.04f, 0.04f, 0.04f);
    F0 = lerp(F0, albedo, metallic);
    float3 F = fresnelSchlick(HdotV, F0); // ks

    float NDF = AnisotropicPattern(position, normal, H, roughness, anisotropy, anisoTile, anisoOverlap, anisoFreq, txlWorldSize);
    if (isnan(NDF) || isinf(NDF)) { result.specular = float3(0.f, 0.f, 999.f); return result; }
    float G = GeometrySmith(normal, NdotV, NdotL, roughness);
    float3 numerator = NDF * G * F;
    float denominator = smax(4.0f * NdotV * NdotL, 1e-4f);
    float3 specular = numerator / denominator;

    float3 kS = F;
    float3 kD = float3(1.0f, 1.0f, 1.0f) - kS;
    kD *= 1.0f - metallic;

    float3 diffuse = kD / PI;

    result.diffuse = diffuse * radiance * NdotL;
    result.specular = specular * radiance * NdotL;

    return result;
}

LightingResult ComputeLightingCheap(float3 lightPos, float3 viewPos, float3 lightColor,
                               float lightIntensity, float attenuationScalar,
                               float3 position, float3 normal, float3 albedo, float metallic, float roughness)
{
    LightingResult result;


    result.diffuse = float3(0.f, 0.f, 0.f);
    result.specular = float3(0.f, 0.f, 0.f);
    float3 L = lightPos - position;
    float3 V = viewPos - position;

    normal = snormalize(normal);

    L = snormalize(L);
    V = snormalize(V);
    float NdotL = smax(dot(normal, L), 0.f);
    float NdotV = smax(dot(normal, V), 0.f);

    // float SSS = 0.2f; // HSPLuminance(albedo); //no SSS in the visualization
    // float VdotL = dot(V, L);
    float3 H = snormalize(V + L);
    float HdotV = dot(H, V);

    if (any(isnan(lightPos)) || any(isinf(lightPos)) || any(isnan(viewPos)) || any(isinf(viewPos))) {// || any(isnan(V)) || any(isinf(V)) || any(isnan(lightVector)) || any(isinf(lightVector))) {
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(0.0f, 999.0f, 0.0f);
        return result;
    }
    if (any(isnan(position)) || any(isinf(position))){
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(0.0f, 999.0f, 999.0f);
        return result;
    }
    if (any(isnan(H)) || any(isinf(H)) || isnan(NdotL) || isinf(NdotL) || isnan(NdotV) || isinf(NdotV)) {
        result.diffuse = float3(0.f, 0.f, 0.f);
        result.specular = float3(999.0f, 0.0f, 999.0f);
        return result;
    }

    float3 dl = lightPos - position;

    float attenuation = 1.0f / smax(dot(dl,dl), 1e-6);
    attenuation *= attenuationScalar;
    float3 radiance = lightColor * lightIntensity * attenuation;

    float3 F0 = float3(0.04f, 0.04f, 0.04f);
    F0 = lerp(F0, albedo, metallic);
    float3 F = fresnelSchlick(HdotV, F0); // ks

    float NDF = DistributionGGX(normal, H, roughness);
    float G = GeometrySmith(normal, NdotV, NdotL, roughness);
    float3 numerator = NDF * G * F;
    float denominator = smax(4.0f * NdotV * NdotL, 1e-4f);
    float3 specular = numerator / denominator;

    float3 kS = F;
    float3 kD = float3(1.0f, 1.0f, 1.0f) - kS;
    kD *= 1.0f - metallic;

    float3 diffuse = kD / PI;

    result.diffuse = diffuse * radiance * NdotL;
    result.specular = specular * radiance * NdotL;

    return result;
}
#endif