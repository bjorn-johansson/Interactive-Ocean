// Unnamed technique, shader CSAssembleMaps
/*$(ShaderResources)*/

// IFFTs output flipped/mirrored data so it needs to be permuted
// real signals only need half the spectrum, as values higher than the nyquist spectrum will be mirrored with
float4 Permute(float4 data, uint3 id) {
    return data * (1.0f - 2.0f * ((id.x + id.y) % 2));
}

/*$(_compute:CSAssembleMaps)*/(uint3 id : SV_DispatchThreadID)
{
    float2 lambda = float2(1, 1);

    for (int i = 0; i < 4; ++i) {
        float4 hTildeDisplacement = _FourierTextures[int3(id.xy, i * 2)];
        float4 htildeSlope = _FourierTextures[int3(id.xy, i * 2 + 1)];

        float2 dxdz = hTildeDisplacement.rg;
        float2 dydxz = hTildeDisplacement.ba;
        float2 dyxdyz = htildeSlope.rg;
        float2 dxxdzz = htildeSlope.ba;

        float3 displacement = float3(lambda.x * dxdz.x, dydxz.x, lambda.y * dxdz.y);
        float2 slopes = dyxdyz / (1 + abs(dxxdzz * lambda));

        _OceanDisplacementTextures[int3(id.xy, i)] = float4(displacement, 1.0f);
        _OceanSlopeTextures[int3(id.xy, i)] = float4(slopes, 0, 1); // TODO: should not be a float4 texture
    }
}

/*
Shader Resources:
	Texture _FourierTextures (as SRV)
	Texture _OceanDisplacementTextures (as UAV)
	Texture _OceanSlopeTextures (as UAV)
*/
