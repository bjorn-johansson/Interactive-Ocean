/*$(ShaderResources)*/
#include "eWave.hlsli"
groupshared float4 fftSharedBuffer[2][SIZE];

/*$(_compute:CSHorizontalIFFT)*/(uint3 DTid : SV_DispatchThreadID)
{
    uint threadIndex = DTid.x;

    //spectral input
    fftSharedBuffer[0][threadIndex] = _FourierTexture[DTid.xy];

    // barrier to ensure threads are synced and to avoid RAW dependencies. it ensures:
    //  all writes to shared memory are completed in current thread.
    //  all threads in this group have executed everything to this point. (including the above)
    GroupMemoryBarrierWithGroupSync();

    bool flag = false; // flip between writing height and velocity
    [unroll]
    for (uint step = 0; step < LOG2_SIZE; ++step)
    {
        uint2 inputIndices;
        float2 twiddle;
        ButterflyValuesInverse(step, threadIndex, inputIndices, twiddle);

        float4 vec = fftSharedBuffer[uint(flag)][inputIndices.y];
        fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndices.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

        flag = !flag;
        GroupMemoryBarrierWithGroupSync();
    }

    _FourierTexture[DTid.xy] = fftSharedBuffer[uint(flag)][threadIndex];
}
