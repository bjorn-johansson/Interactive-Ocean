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

    //for (int i = 0; i < 4; ++i) {
        float4 hTildeDisplacement = _FourierTextures[int3(id.xy, id.z * 2)];
        float4 htildeSlope = _FourierTextures[int3(id.xy, id.z * 2 + 1)];

        float2 dxdz = hTildeDisplacement.rg;
        float2 dydxz = hTildeDisplacement.ba;
        float2 dyxdyz = htildeSlope.rg;
        float2 dxxdzz = htildeSlope.ba;

        float3 displacement = float3(lambda.x * dxdz.x, dydxz.x, lambda.y * dxdz.y);
        float2 slopes = dyxdyz / (1 + abs(dxxdzz * lambda));

        //making displacement and slopemaps into single-layer textures would remove a shit ton of texture reads + memory usage.
        //however, the ocean would only tile if each layers simulation size was an integer division of the largest sim. 
        //This also means that the largest area the ocean could go without visible repetition would be equal to the largest sim size.
        //Finally, a high-frequency texture would have to be mapped to a much larger area, making us lose a shit ton of detail.
        _OceanDisplacementTextures[int3(id.xy, id.z)] = float4(displacement, 1.0f);
        _OceanSlopeTextures[int3(id.xy, id.z)] = slopes; // TODO: should not be a float4 texture
    //}
}

/*
Shader Resources:
	Texture _FourierTextures (as SRV)
	Texture _OceanDisplacementTextures (as UAV)
	Texture _OceanSlopeTextures (as UAV)
*/
