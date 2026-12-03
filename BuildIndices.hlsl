// Unnamed technique, shader CSBuildOceanIndices
/*$(ShaderResources)*/

/*$(_compute:CSBuildOceanIndices)*/ (uint3 DTid : SV_DispatchThreadID)
{
    const uint quadCount = 512u;
    if (DTid.x >= quadCount || DTid.y >= quadCount)
        return;

    const uint vertCountSide = quadCount + 1u;

    uint v00 = DTid.y * vertCountSide + DTid.x;
    uint v01 = (DTid.y + 1u) * vertCountSide + DTid.x;
    uint v10 = DTid.y * vertCountSide + (DTid.x + 1u);
    uint v11 = (DTid.y + 1u) * vertCountSide + (DTid.x + 1u);

    uint baseIdx = (DTid.y * quadCount + DTid.x) * 6u;

    // Clockwise winding
    _OceanIndices[baseIdx + 0u] = v00;
    _OceanIndices[baseIdx + 1u] = v01;
    _OceanIndices[baseIdx + 2u] = v10;
    _OceanIndices[baseIdx + 3u] = v10;
    _OceanIndices[baseIdx + 4u] = v01;
    _OceanIndices[baseIdx + 5u] = v11;
}

/*
Shader Resources:
    Buffer _OceanIndices (as UAV)
*/