// Unnamed technique, shader CSHorizontalFFT
/*$(ShaderResources)*/
#define PONY_PI 3.14159265f
#define TWO_PONY_PI 6.28318531f

float2 ComplexMult(float2 a, float2 b) {
    return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}

// Rotates our spectrum through time.
// Think of it as a stack of papers with spectrumtextures on it, where this moves down the stack
float2 EulerFormula(float x) {
    return float2(cos(x), sin(x));
}
static const uint SIZE = 512;
static const uint LOG2_SIZE = 9;

void ButterflyValues(uint step, uint index, out uint2 indicies, out float2 twiddle) {
    uint b = SIZE >> (step + 1);        // Stride for this stage
    uint groupOffset = (index / b) * b; // Offset for this butterfly group
    uint i = (groupOffset + index) % SIZE;
    twiddle.x = cos(-TWO_PONY_PI / SIZE * groupOffset);
    twiddle.y = sin(-TWO_PONY_PI / SIZE * groupOffset);

    // invert twiddle.y to invert the fourier transform.
    twiddle.y = -twiddle.y;
    indicies = uint2(i, i + b);
}

groupshared float4 fftSharedBuffer[2][SIZE];

/*$(_compute:CSHorizontalFFT)*/(uint3 id : SV_DispatchThreadID)
{
    uint threadIndex = id.x;
    for (int layerIndex = 0; layerIndex < 8; layerIndex++) {

        fftSharedBuffer[0][threadIndex] = _SpectrumTextures[int3(id.xy, layerIndex)];

        // barrier to ensure threads are synced and to avoid RAW dependencies. it ensures:
        //  all writes to shared memory are completed in current thread.
        //  all threads in this group have executed everything to this point. (including the above)
        GroupMemoryBarrierWithGroupSync();

        bool flag = false; // flip between writing displacement and slope
        [unroll]
        for (uint step = 0; step < LOG2_SIZE; ++step) {
            uint2 inputIndicies;
            float2 twiddle;
            ButterflyValues(step, threadIndex, inputIndicies, twiddle);

            float4 vec = fftSharedBuffer[uint(flag)][inputIndicies.y];
            fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndicies.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

            flag = !flag;

            GroupMemoryBarrierWithGroupSync();
        }
        _FourierTextures[int3(id.xy, layerIndex)] = fftSharedBuffer[uint(flag)][threadIndex];
    }
}

// IFFTs output flipped/mirrored data so it needs to be permuted
// real signals only need half the spectrum, as values higher than the nyquist spectrum will be mirrored
float4 Permute(float4 data, uint3 id) {
    return data * (1.0f - 2.0f * ((id.x + id.y) % 2));
}

/*$(_compute:CSVerticalFFT)*/ (uint3 id: SV_DispatchThreadID)
{
    uint threadIndex = id.x;
    for (int layerIndex = 0; layerIndex < 8; layerIndex++) {
        fftSharedBuffer[0][threadIndex] = _FourierTextures[int3(id.yx, layerIndex)];

        // barrier to ensure threads are synced and to avoid RAW dependencies. it ensures:
        //  all writes to shared memory are completed in current thread.
        //  all threads in this group have executed everything to this point. (including the above)
        GroupMemoryBarrierWithGroupSync();

        bool flag = false; // flip between writing displacement and slope
        [unroll]
        for (uint step = 0; step < LOG2_SIZE; ++step) {
            uint2 inputIndicies;
            float2 twiddle;
            ButterflyValues(step, threadIndex, inputIndicies, twiddle);

            float4 vec = fftSharedBuffer[uint(flag)][inputIndicies.y];
            fftSharedBuffer[uint(!flag)][threadIndex] = fftSharedBuffer[uint(flag)][inputIndicies.x]
            + float4(ComplexMult(twiddle, vec.xy), ComplexMult(twiddle, vec.zw));

            flag = !flag;

            GroupMemoryBarrierWithGroupSync();
        }

        //float2 lambda = float2(1, 1); //stretch final output
        //
        //float4 hTildeDisplacement = Permute(fftSharedBuffer[uint(flag)][threadIndex], id);


        float4 result = Permute(fftSharedBuffer[uint(flag)][threadIndex], id);
        _FourierTextures[int3(id.yx, layerIndex)] = result;
        //float2 dxdz = hTildeDisplacement.rg;
        //float2 dydxz = hTildeDisplacement.ba;
//
        //float4 displacement = float4(lambda.x * dxdz.x, dydxz.x, lambda.y * dxdz.y, 0.0);
//
        //_FourierTextures[int3(id.yx, layerIndex)] = displacement;
    }
}

/*
Shader Resources:
	Texture _SpectrumTextures (as SRV)
	Texture _FourierTextures (as UAV)
*/
