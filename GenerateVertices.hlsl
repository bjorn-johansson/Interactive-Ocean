// Unnamed technique, shader CSGenerateVertices
/*$(ShaderResources)*/

/*$(_compute:CSGenerateVertices)*/(uint2 DTid : SV_DispatchThreadID)
{
    uint index = DTid.x + DTid.y * 2048u;
    _VertexBuffer[index] = float3(DTid.x, 0.f, DTid.y) / 2.f;
}

/*
Shader Resources:
	Buffer _VertexBuffer (as UAV)
*/
