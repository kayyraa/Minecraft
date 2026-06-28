local ShaderModule = {}
ShaderModule.Shader = nil
ShaderModule.PixelSize = 1
local AtlasTex = nil
local WorldTex = nil
local WaterTex = nil
local DepthTex = nil
local NormalTex = nil
local WorldModuleRef = nil
local TotalTime = 0

local function SafeUnpack(Tbl)
    if not Tbl or #Tbl == 0 then return {0} end
    return Tbl
end

function ShaderModule.Init(WorldModule, Camera)
    WorldModuleRef = WorldModule
    local Sx, Sy, Sz = WorldModule.GetDimensions()
    local MaxBlocks = 16

    WaterTex = WorldModule.GetWaterTexture()
    DepthTex = WorldModule.GetDepthTexture()
    NormalTex = WorldModule.GetNormalAtlasTexture()

    local PixelShader = [[
        extern vec2 Resolution;
        extern vec3 CameraPos;
        extern vec3 CameraForward;
        extern vec3 CameraRight;
        extern vec3 CameraUp;
        extern float Fov;
        extern Image WorldTex;
        extern Image AtlasTex;
        extern Image WaterTex;
        extern Image DepthTex;
        extern Image NormalTex;

        extern vec4 BlockFaceData[96];
        extern vec4 BlockNormalData[96];
        extern vec4 BlockLightCol[16];
        extern float BlockLightStr[16];
        extern float BlockReflect[16];
        extern float BlockRoughness[16];
        extern float BlockRefraction[16];
        extern float BlockUseTextureAlpha[16];
        extern float BlockOpacity[16];
        extern float BlockAnimFPS[16];
        extern float BlockAnimFrameCount[16];
        extern float BlockUseNormalMap[16];

        extern vec4 LightPos[32];
        extern vec4 LightCol[32];
        extern int LightCount;

        extern float PixelSize;
        extern float Time;
        extern int WorldSizeX;
        extern int WorldSizeY;
        extern int WorldSizeZ;
        extern vec2 WorldOffset;
        extern vec2 WorldTexSize;

        extern vec3 TargetBlockPos;
        extern float HasTarget;
        extern float BreakProgress;
        extern Image CrackTex;

        extern int EntityCount;
        extern vec4 EntityPos[50];
        extern float EntityBlockId[50];
        extern float EntityTimeOffset[50];

        struct HitInfo {
            bool Hit;
            vec3 Color;
            int BlockId;
            vec3 Normal;
            vec3 HitPos;
            float T;
            vec3 RawTexColor;
            float RawTexAlpha;
            float Roughness;
        };

        vec3 SunDir;

        float Random(ivec2 Seed) {
            return fract(sin(float(Seed.x * 171 + Seed.y * 231) + Time * 0.123) * 43758.5453);
        }

        vec3 SkyColor(vec3 Dir) {
            float Horizon = smoothstep(-0.1, 0.1, Dir.y);
            vec3 Sky = mix(vec3(0.6,0.5,0.4), vec3(0.4,0.6,1.0), Horizon);
            float SunGlow = max(0.0, dot(normalize(Dir), normalize(SunDir)));
            SunGlow = pow(SunGlow, 64.0);
            Sky += vec3(1.0,0.9,0.6) * SunGlow;
            return Sky;
        }

        bool IsTransparent(int BlockId) {
            return BlockId == 5 || BlockUseTextureAlpha[BlockId] > 0.5;
        }

        bool IsBlockSolid(int BlockId) {
            return BlockId > 0 && !IsTransparent(BlockId);
        }

        float HardVisibility(vec3 From, vec3 To) {
            vec3 Dir = To - From;
            float Dist = length(Dir);
            Dir = Dir / Dist;
            ivec3 MapPos = ivec3(floor(From));
            ivec3 Step;
            vec3 TMax, TDelta;
            Step.x = (Dir.x > 0.0) ? 1 : -1;
            TMax.x = (Dir.x > 0.0) ? (float(MapPos.x + 1) - From.x) / Dir.x : (From.x - float(MapPos.x)) / -Dir.x;
            TDelta.x = abs(1.0 / Dir.x);
            Step.y = (Dir.y > 0.0) ? 1 : -1;
            TMax.y = (Dir.y > 0.0) ? (float(MapPos.y + 1) - From.y) / Dir.y : (From.y - float(MapPos.y)) / -Dir.y;
            TDelta.y = abs(1.0 / Dir.y);
            Step.z = (Dir.z > 0.0) ? 1 : -1;
            TMax.z = (Dir.z > 0.0) ? (float(MapPos.z + 1) - From.z) / Dir.z : (From.z - float(MapPos.z)) / -Dir.z;
            TDelta.z = abs(1.0 / Dir.z);
            float T = 0.0;
            for (int I = 0; I < 256; I++) {
                if (T >= Dist) break;
                if (MapPos.x >= 0 && MapPos.x < WorldSizeX &&
                    MapPos.y >= 0 && MapPos.y < WorldSizeY &&
                    MapPos.z >= 0 && MapPos.z < WorldSizeZ) {
                    float TexU = (float(MapPos.x) + float(MapPos.y) * float(WorldSizeX) + 0.5) / WorldTexSize.x;
                    float TexV = (float(MapPos.z) + 0.5) / WorldTexSize.y;
                    if (IsBlockSolid(int(Texel(WorldTex, vec2(TexU, TexV)).r * 255.0))) return 0.0;
                }
                if (TMax.x < TMax.y) {
                    if (TMax.x < TMax.z) { T = TMax.x; TMax.x += TDelta.x; MapPos.x += Step.x; }
                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; }
                } else {
                    if (TMax.y < TMax.z) { T = TMax.y; TMax.y += TDelta.y; MapPos.y += Step.y; }
                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; }
                }
            }
            return 1.0;
        }

        float SampleDepthSmooth(vec2 Uv) {
            return Texel(DepthTex, Uv).r;
        }

        HitInfo CastRay(vec3 Origin, vec3 Dir, bool SkipTransparent) {
            ivec3 MapPos = ivec3(floor(Origin));
            ivec3 Step;
            vec3 TMax, TDelta;
            Step.x = (Dir.x > 0.0) ? 1 : -1;
            TMax.x = (Dir.x > 0.0) ? (float(MapPos.x + 1) - Origin.x) / Dir.x : (Origin.x - float(MapPos.x)) / -Dir.x;
            TDelta.x = abs(1.0 / Dir.x);
            Step.y = (Dir.y > 0.0) ? 1 : -1;
            TMax.y = (Dir.y > 0.0) ? (float(MapPos.y + 1) - Origin.y) / Dir.y : (Origin.y - float(MapPos.y)) / -Dir.y;
            TDelta.y = abs(1.0 / Dir.y);
            Step.z = (Dir.z > 0.0) ? 1 : -1;
            TMax.z = (Dir.z > 0.0) ? (float(MapPos.z + 1) - Origin.z) / Dir.z : (Origin.z - float(MapPos.z)) / -Dir.z;
            TDelta.z = abs(1.0 / Dir.z);
            int Side = 0;
            float T = 0.0;
            HitInfo Result;
            Result.Hit = false;
            Result.Color = SkyColor(Dir);
            Result.BlockId = 0;
            Result.Normal = vec3(0.0);
            Result.HitPos = Origin;
            Result.T = 256.0;
            Result.RawTexColor = vec3(1.0);
            Result.RawTexAlpha = 1.0;
            Result.Roughness = 0.0;

            for (int I = 0; I < 120; I++) {
                if (MapPos.x < 0 || MapPos.x >= WorldSizeX || MapPos.y < 0 || MapPos.y >= WorldSizeY || MapPos.z < 0 || MapPos.z >= WorldSizeZ) break;
                if (T > 256.0) break;

                float TexU = (float(MapPos.x) + float(MapPos.y) * float(WorldSizeX) + 0.5) / WorldTexSize.x;
                float TexV = (float(MapPos.z) + 0.5) / WorldTexSize.y;
                int BlockId = int(Texel(WorldTex, vec2(TexU, TexV)).r * 255.0);

                if (BlockId > 0 && (!SkipTransparent || !IsTransparent(BlockId))) {
                    vec3 Normal;
                    if (Side == 0) Normal = vec3(-1,0,0);
                    else if (Side == 1) Normal = vec3(1,0,0);
                    else if (Side == 2) Normal = vec3(0,-1,0);
                    else if (Side == 3) Normal = vec3(0,1,0);
                    else if (Side == 4) Normal = vec3(0,0,-1);
                    else Normal = vec3(0,0,1);

                    vec3 HitPos = Origin + Dir * T;

                    if (BlockId == 5) {
                        float WaterMaxY = float(MapPos.y) + 0.875;
                        if (Side == 3) {
                            HitPos.y = WaterMaxY;
                            if (Dir.y != 0.0) T = (HitPos.y - Origin.y) / Dir.y;
                        } else if (Side != 2) {
                            if (HitPos.y > WaterMaxY) {
                                if (TMax.x < TMax.y) {
                                    if (TMax.x < TMax.z) { T = TMax.x; TMax.x += TDelta.x; MapPos.x += Step.x; Side = (Step.x > 0) ? 0 : 1; }
                                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; Side = (Step.z > 0) ? 4 : 5; }
                                } else {
                                    if (TMax.y < TMax.z) { T = TMax.y; TMax.y += TDelta.y; MapPos.y += Step.y; Side = (Step.y > 0) ? 2 : 3; }
                                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; Side = (Step.z > 0) ? 4 : 5; }
                                }
                                continue;
                            }
                        }
                    }

                    float HitU, HitV;
                    if (Side == 0 || Side == 1) { HitU = HitPos.z - floor(HitPos.z); HitV = 1.0 - (HitPos.y - floor(HitPos.y)); }
                    else if (Side == 2 || Side == 3) { HitU = HitPos.x - floor(HitPos.x); HitV = 1.0 - (HitPos.z - floor(HitPos.z)); }
                    else { HitU = HitPos.x - floor(HitPos.x); HitV = 1.0 - (HitPos.y - floor(HitPos.y)); }

                    vec4 TexColor;
                    if (BlockId == 5) {
                        float AnimFPS = BlockAnimFPS[BlockId];
                        float FrameCount = BlockAnimFrameCount[BlockId];
                        int Frame = int(mod(Time * AnimFPS, FrameCount));
                        float AnimV = (float(Frame) + HitV) / FrameCount;
                        TexColor = Texel(WaterTex, vec2(HitU, AnimV));
                    } else {
                        int FaceIdx = BlockId * 6 + Side;
                        vec4 FaceUV = BlockFaceData[FaceIdx];
                        float AtlasU = mix(FaceUV.x, FaceUV.z, HitU);
                        float AtlasV;

                        float AnimFPS = BlockAnimFPS[BlockId];
                        float FrameCount = BlockAnimFrameCount[BlockId];
                        if (AnimFPS > 0.0 && FrameCount > 1.0) {
                            int Frame = int(mod(Time * AnimFPS, FrameCount));
                            float FrameHeight = (FaceUV.w - FaceUV.y) / FrameCount;
                            AtlasV = FaceUV.y + (float(Frame) + HitV) * FrameHeight;
                        } else {
                            AtlasV = mix(FaceUV.y, FaceUV.w, HitV);
                        }
                        TexColor = Texel(AtlasTex, vec2(AtlasU, AtlasV));
                    }

                    Result.RawTexColor = TexColor.rgb;
                    float RawAlpha = TexColor.a;
                    if (BlockUseTextureAlpha[BlockId] > 0.5) RawAlpha *= BlockOpacity[BlockId];
                    Result.RawTexAlpha = RawAlpha;
                    vec3 Albedo = TexColor.rgb;

                    float pixelRoughness = BlockRoughness[BlockId];
                    vec3 N = Normal;
                    if (BlockUseNormalMap[BlockId] > 0.5) {
                        vec3 T, B;
                        if (abs(N.x) > 0.5) {
                            T = normalize(vec3(0.0, 0.0, 1.0));
                            B = normalize(cross(N, T));
                        } else if (abs(N.y) > 0.5) {
                            T = normalize(vec3(1.0, 0.0, 0.0));
                            B = normalize(cross(N, T));
                        } else {
                            T = normalize(vec3(1.0, 0.0, 0.0));
                            B = normalize(cross(N, T));
                        }
                        mat3 TBN = mat3(T, B, N);
                        vec2 NormUV = vec2(mix(BlockNormalData[BlockId * 6 + Side].x, BlockNormalData[BlockId * 6 + Side].z, HitU),
                                           mix(BlockNormalData[BlockId * 6 + Side].y, BlockNormalData[BlockId * 6 + Side].w, HitV));
                        vec3 TexNorm = Texel(NormalTex, NormUV).rgb * 2.0 - 1.0;
                        N = normalize(TBN * TexNorm);
                    }
                    Result.Roughness = pixelRoughness;

                    float Ambient = 0.2;
                    vec3 LitColor = Albedo * Ambient;

                    for (int L = 0; L < LightCount; L++) {
                        vec3 LPos = LightPos[L].xyz;
                        float Range = LightPos[L].w;
                        vec3 LCol = LightCol[L].rgb;
                        float IsSun = LightCol[L].a;
                        vec3 ToLight = LPos - HitPos;
                        float Dist = length(ToLight);
                        if (Dist > 0.0) {
                            float Vis;
                            if (IsSun > 0.5) {
                                Vis = HardVisibility(HitPos + N * 0.001, LPos);
                            } else {
                                Vis = 1.0;
                            }
                            float Atten;
                            if (IsSun > 0.5) {
                                Atten = 1.0;
                            } else {
                                float safeRange = max(Range, 0.001);
                                Atten = max(0.0, 1.0 - Dist / safeRange);
                            }
                            float NdL = max(0.0, dot(N, ToLight / Dist));
                            LitColor += LCol * Atten * Vis * Albedo * NdL * 1.0;
                        }
                    }

                    vec4 Emission = BlockLightCol[BlockId] * BlockLightStr[BlockId];
                    LitColor += Emission.rgb;
                    LitColor = min(LitColor, Albedo * 1.5);
                    Result.Color = LitColor;
                    Result.Hit = true;
                    Result.BlockId = BlockId;
                    Result.Normal = Normal;
                    Result.HitPos = HitPos;
                    Result.T = T;
                    break;
                }

                if (TMax.x < TMax.y) {
                    if (TMax.x < TMax.z) { T = TMax.x; TMax.x += TDelta.x; MapPos.x += Step.x; Side = (Step.x > 0) ? 0 : 1; }
                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; Side = (Step.z > 0) ? 4 : 5; }
                } else {
                    if (TMax.y < TMax.z) { T = TMax.y; TMax.y += TDelta.y; MapPos.y += Step.y; Side = (Step.y > 0) ? 2 : 3; }
                    else { T = TMax.z; TMax.z += TDelta.z; MapPos.z += Step.z; Side = (Step.z > 0) ? 4 : 5; }
                }
            }
            return Result;
        }

        vec3 GlossyReflection(vec3 HitPos, vec3 Normal, float Roughness, vec3 Incident, ivec2 ScreenCoord) {
            if (Roughness <= 0.0) return CastRay(HitPos + Normal * 0.01, reflect(Incident, Normal), false).Color;
            vec3 ReflDir = reflect(Incident, Normal);
            vec3 Tangent = abs(Normal.y) < 0.999 ? cross(ReflDir, vec3(0,1,0)) : cross(ReflDir, vec3(1,0,0));
            Tangent = normalize(Tangent);
            vec3 Binormal = cross(ReflDir, Tangent);
            vec3 Result = vec3(0.0);
            int Samples = 3;
            for (int I = 0; I < Samples; I++)
            for (int J = 0; J < Samples; J++) {
                float U = (float(I) + Random(ScreenCoord + ivec2(I*13, J*31))) / float(Samples);
                float V = (float(J) + Random(ScreenCoord + ivec2(I*27, J*47))) / float(Samples);
                vec3 SampleDir = normalize(ReflDir + Tangent * (U*2.0-1.0)*Roughness + Binormal * (V*2.0-1.0)*Roughness);
                Result += CastRay(HitPos + Normal * 0.01, SampleDir, false).Color;
            }
            return Result / float(Samples*Samples);
        }

        vec4 effect(vec4 Color, Image Tex, vec2 TexCoord, vec2 ScreenCoord) {
            vec2 SnappedCoord = floor(ScreenCoord / PixelSize) * PixelSize + PixelSize * 0.5;
            vec2 Uv = (SnappedCoord - 0.5 * Resolution) / Resolution.y;

            SunDir = normalize(vec3(0.4, 1.0, 0.3));
            if (LightCount > 0 && LightCol[0].a > 0.5) SunDir = normalize(LightPos[0].xyz - vec3(0.0));

            vec3 CamWorld = CameraPos - vec3(WorldOffset.x, 0.0, WorldOffset.y);
            vec3 RayDir = normalize(CameraForward + CameraRight * Uv.x * Fov + CameraUp * Uv.y * Fov);
            vec3 OriginalRayDir = RayDir;

            ivec3 CamBlock = ivec3(floor(CamWorld));
            float TexUCam = (float(CamBlock.x) + float(CamBlock.y) * float(WorldSizeX) + 0.5) / WorldTexSize.x;
            float TexVCam = (float(CamBlock.z) + 0.5) / WorldTexSize.y;
            bool CameraUnderwater = (int(Texel(WorldTex, vec2(TexUCam, TexVCam)).r * 255.0) == 5);

            if (CameraUnderwater) {
                RayDir = normalize(RayDir + CameraRight * sin(Time*8.0 + ScreenCoord.y*0.15)*0.12 + CameraUp * cos(Time*6.5 - ScreenCoord.x*0.15)*0.12);
            }

            HitInfo FirstHit = CastRay(CamWorld, RayDir, false);
            vec3 FinalColor = FirstHit.Color;

            if (FirstHit.Hit && FirstHit.BlockId == 5 && !CameraUnderwater) {
                vec3 WaterSurfacePoint = FirstHit.HitPos;
                vec3 WaterNormal = FirstHit.Normal;

                ivec3 WaterBlock = ivec3(floor(WaterSurfacePoint.x), floor(WaterSurfacePoint.y), floor(WaterSurfacePoint.z));
                float DepthU = (float(WaterBlock.x) + 0.5) / float(WorldSizeX);
                float DepthV = (float(WaterBlock.z) + 0.5) / float(WorldSizeZ);
                float DepthSample = SampleDepthSmooth(vec2(DepthU, DepthV));

                float Reflectivity = mix(0.45, BlockReflect[5], smoothstep(0.0, 0.9, DepthSample));

                vec3 WaterTexColor = FirstHit.RawTexColor;

                vec3 ReflectionColor = GlossyReflection(WaterSurfacePoint, WaterNormal, BlockRoughness[5], OriginalRayDir, ivec2(ScreenCoord));

                float Eta = 1.0 / 1.333;
                vec3 RefractedDir = refract(OriginalRayDir, WaterNormal, Eta);
                if (dot(RefractedDir, RefractedDir) > 0.0) {
                    float DistortX = sin(WaterSurfacePoint.x * 4.0 + Time * 2.0) * 0.02;
                    float DistortZ = cos(WaterSurfacePoint.z * 4.0 - Time * 2.5) * 0.02;
                    RefractedDir = normalize(RefractedDir + vec3(DistortX, 0.0, DistortZ));
                } else {
                    RefractedDir = OriginalRayDir;
                }

                vec3 RefractionOrigin = WaterSurfacePoint + OriginalRayDir * 0.01;
                HitInfo RefractionHit = CastRay(RefractionOrigin, RefractedDir, true);
                vec3 RefractionColor = RefractionHit.Color;

                vec3 SurfaceColor = mix(WaterTexColor, ReflectionColor, Reflectivity);
                FinalColor = mix(RefractionColor, SurfaceColor, Reflectivity);
            } else if (FirstHit.Hit && BlockUseTextureAlpha[FirstHit.BlockId] > 0.5 && !CameraUnderwater) {
                float Roughness = BlockRoughness[FirstHit.BlockId];
                float Reflectivity = BlockReflect[FirstHit.BlockId];
                float Refraction = BlockRefraction[FirstHit.BlockId];
                vec3 SurfaceColor = FirstHit.Color;
                if (Reflectivity > 0.0) SurfaceColor = mix(SurfaceColor, GlossyReflection(FirstHit.HitPos, FirstHit.Normal, Roughness, OriginalRayDir, ivec2(ScreenCoord)), Reflectivity);
                vec3 BehindColor = vec3(0.0);
                if (Refraction > 0.0) {
                    vec3 RefractedDir = refract(OriginalRayDir, FirstHit.Normal, 1.0/Refraction);
                    if (dot(RefractedDir, RefractedDir) > 0.0)
                        BehindColor = CastRay(FirstHit.HitPos + FirstHit.Normal*0.001, RefractedDir, true).Color;
                }
                if (BehindColor == vec3(0.0)) BehindColor = CastRay(FirstHit.HitPos + OriginalRayDir*0.01, OriginalRayDir, true).Color;
                FinalColor = mix(BehindColor, SurfaceColor, FirstHit.RawTexAlpha);
            } else if (FirstHit.Hit && BlockReflect[FirstHit.BlockId] > 0.0 && !CameraUnderwater) {
                float Roughness = BlockRoughness[FirstHit.BlockId];
                FinalColor = mix(FirstHit.Color, GlossyReflection(FirstHit.HitPos, FirstHit.Normal, Roughness, OriginalRayDir, ivec2(ScreenCoord)), BlockReflect[FirstHit.BlockId]);
            }

            for (int E = 0; E < EntityCount; E++) {
                if (EntityBlockId[E] <= 0.0) continue;
                float Angle = Time * 1.5 + EntityTimeOffset[E] * 2.0;
                vec3 EP = EntityPos[E].xyz;
                vec3 RelPos = CamWorld - EP;
                float CosA = cos(-Angle), SinA = sin(-Angle);
                vec3 LocalPos = vec3(CosA*RelPos.x - SinA*RelPos.z, RelPos.y, SinA*RelPos.x + CosA*RelPos.z);
                vec3 LocalRayDir = vec3(CosA*RayDir.x - SinA*RayDir.z, RayDir.y, SinA*RayDir.x + CosA*RayDir.z);
                float HalfSize = 0.2;
                vec3 BoxMin = vec3(-HalfSize), BoxMax = vec3(HalfSize);
                vec3 T1 = (BoxMin - LocalPos) / LocalRayDir;
                vec3 T2 = (BoxMax - LocalPos) / LocalRayDir;
                vec3 Tmin = min(T1, T2), Tmax = max(T1, T2);
                float TNear = max(max(Tmin.x, Tmin.y), Tmin.z);
                float TFar  = min(min(Tmax.x, Tmax.y), Tmax.z);
                if (TNear <= TFar && TFar > 0.0 && TNear < FirstHit.T) {
                    float THit = max(0.0, TNear);
                    vec3 LocalHit = LocalPos + LocalRayDir * THit;
                    vec3 LocalNormal = vec3(0.0);
                    if (abs(LocalHit.x - BoxMin.x) < 0.001) LocalNormal = vec3(-1,0,0);
                    else if (abs(LocalHit.x - BoxMax.x) < 0.001) LocalNormal = vec3(1,0,0);
                    else if (abs(LocalHit.y - BoxMin.y) < 0.001) LocalNormal = vec3(0,-1,0);
                    else if (abs(LocalHit.y - BoxMax.y) < 0.001) LocalNormal = vec3(0,1,0);
                    else if (abs(LocalHit.z - BoxMin.z) < 0.001) LocalNormal = vec3(0,0,-1);
                    else if (abs(LocalHit.z - BoxMax.z) < 0.001) LocalNormal = vec3(0,0,1);
                    int Face = (LocalNormal.x < -0.5) ? 0 : (LocalNormal.x > 0.5) ? 1 : (LocalNormal.y < -0.5) ? 2 : (LocalNormal.y > 0.5) ? 3 : (LocalNormal.z < -0.5) ? 4 : 5;
                    float HitU = (Face < 2) ? (LocalHit.z - BoxMin.z) / (BoxMax.z - BoxMin.z) : (LocalHit.x - BoxMin.x) / (BoxMax.x - BoxMin.x);
                    float HitV = (Face < 2) ? 1.0 - (LocalHit.y - BoxMin.y) / (BoxMax.y - BoxMin.y) : (Face < 4) ? 1.0 - (LocalHit.z - BoxMin.z) / (BoxMax.z - BoxMin.z) : 1.0 - (LocalHit.y - BoxMin.y) / (BoxMax.y - BoxMin.y);
                    int BlockId = int(EntityBlockId[E]);
                    vec4 FaceUV = BlockFaceData[BlockId * 6 + Face];
                    vec4 TexColor = Texel(AtlasTex, vec2(mix(FaceUV.x, FaceUV.z, HitU), mix(FaceUV.y, FaceUV.w, HitV)));
                    vec3 LitColor = TexColor.rgb * 0.5;
                    FinalColor = LitColor;
                    FirstHit.T = THit;
                    break;
                }
            }

            if (FirstHit.Hit && HasTarget > 0.5) {
                ivec3 HitBlock = ivec3(FirstHit.HitPos - FirstHit.Normal * 0.1);
                if (HitBlock == ivec3(TargetBlockPos)) {
                    float HitU, HitV;
                    if (abs(FirstHit.Normal.x) > 0.5) { HitU = FirstHit.HitPos.z - floor(FirstHit.HitPos.z); HitV = 1.0 - (FirstHit.HitPos.y - floor(FirstHit.HitPos.y)); }
                    else if (abs(FirstHit.Normal.y) > 0.5) { HitU = FirstHit.HitPos.x - floor(FirstHit.HitPos.x); HitV = 1.0 - (FirstHit.HitPos.z - floor(FirstHit.HitPos.z)); }
                    else { HitU = FirstHit.HitPos.x - floor(FirstHit.HitPos.x); HitV = 1.0 - (FirstHit.HitPos.y - floor(FirstHit.HitPos.y)); }
                    float Edge = max((FirstHit.T * Fov) / Resolution.y, 0.001);
                    if (HitU < Edge || HitU > 1.0 - Edge || HitV < Edge || HitV > 1.0 - Edge) FinalColor = vec3(0.0);
                    if (BreakProgress > 0.0) {
                        int Stage = int(BreakProgress * 5.999);
                        vec4 CrackSample = Texel(CrackTex, vec2((float(Stage) + HitU) / 6.0, HitV));
                        FinalColor = mix(FinalColor, CrackSample.rgb * 0.3, CrackSample.a * 0.8);
                    }
                }
            }

            if (CameraUnderwater) FinalColor = mix(FinalColor, vec3(0.3,0.6,0.9), 0.15);
            return vec4(FinalColor, 1.0);
        }
    ]]

    ShaderModule.Shader = love.graphics.newShader(PixelShader)
    AtlasTex = WorldModule.GetAtlasTexture()
    WorldTex = WorldModule.GetWorldTexture()
    ShaderModule.AtlasTex = AtlasTex
    AtlasTex:setFilter("nearest", "nearest")
    WorldTex:setFilter("nearest", "nearest")
    DepthTex:setFilter("linear", "linear")
    NormalTex:setFilter("linear", "linear")
    ShaderModule.Shader:send("WorldTex", WorldTex)
    ShaderModule.Shader:send("AtlasTex", AtlasTex)
    ShaderModule.Shader:send("WaterTex", WaterTex)
    ShaderModule.Shader:send("DepthTex", DepthTex)
    ShaderModule.Shader:send("NormalTex", NormalTex)
    ShaderModule.Shader:send("Fov", math.tan(math.rad(Camera.Fov)))
    ShaderModule.Shader:send("BlockFaceData", unpack(SafeUnpack(WorldModule.GetBlockFaceDataFlat())))
    ShaderModule.Shader:send("BlockNormalData", unpack(SafeUnpack(WorldModule.GetBlockNormalDataFlat())))
    ShaderModule.Shader:send("BlockLightCol", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("LightColor", MaxBlocks))))
    ShaderModule.Shader:send("BlockLightStr", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("LightStrength", MaxBlocks))))
    ShaderModule.Shader:send("BlockReflect", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("Reflectivity", MaxBlocks))))
    ShaderModule.Shader:send("BlockRoughness", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("Roughness", MaxBlocks))))
    ShaderModule.Shader:send("BlockRefraction", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("Refraction", MaxBlocks))))
    ShaderModule.Shader:send("BlockUseTextureAlpha", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("UseTextureAlpha", MaxBlocks))))
    ShaderModule.Shader:send("BlockOpacity", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("Opacity", MaxBlocks))))
    ShaderModule.Shader:send("BlockAnimFPS", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("AnimFPS", MaxBlocks))))
    ShaderModule.Shader:send("BlockAnimFrameCount", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("AnimFrameCount", MaxBlocks))))
    ShaderModule.Shader:send("BlockUseNormalMap", unpack(SafeUnpack(WorldModule.GetBlockAttribArray("UseNormalMap", MaxBlocks))))
    ShaderModule.Shader:send("PixelSize", ShaderModule.PixelSize)
    ShaderModule.Shader:send("WorldSizeX", Sx)
    ShaderModule.Shader:send("WorldSizeY", Sy)
    ShaderModule.Shader:send("WorldSizeZ", Sz)
    ShaderModule.Shader:send("WorldOffset", {0, 0})
    ShaderModule.Shader:send("WorldTexSize", {Sx * Sy, Sz})
    ShaderModule.Shader:send("LightCount", 0)
    ShaderModule.Shader:send("HasTarget", 0)
    ShaderModule.Shader:send("BreakProgress", 0)
    ShaderModule.Shader:send("EntityCount", 0)
end

function ShaderModule.SetPixelSize(Size)
    ShaderModule.PixelSize = Size
    if ShaderModule.Shader then ShaderModule.Shader:send("PixelSize", Size) end
end

function ShaderModule.UpdateTime(Dt)
    TotalTime = TotalTime + Dt
    if ShaderModule.Shader then ShaderModule.Shader:send("Time", TotalTime) end
end

function ShaderModule.SetCameraUniforms(Camera)
    local Forward = {}
    Forward.Px = -math.sin(Camera.Yaw) * math.cos(Camera.Pitch)
    Forward.Py = math.sin(Camera.Pitch)
    Forward.Pz = math.cos(Camera.Yaw) * math.cos(Camera.Pitch)
    local Right = {}
    Right.Px = math.cos(Camera.Yaw)
    Right.Py = 0
    Right.Pz = math.sin(Camera.Yaw)
    local Up = {}
    Up.Px = Right.Py * Forward.Pz - Right.Pz * Forward.Py
    Up.Py = Right.Pz * Forward.Px - Right.Px * Forward.Pz
    Up.Pz = Right.Px * Forward.Py - Right.Py * Forward.Px
    ShaderModule.Shader:send("CameraPos", {Camera.Px, Camera.Py, Camera.Pz})
    ShaderModule.Shader:send("CameraForward", {Forward.Px, Forward.Py, Forward.Pz})
    ShaderModule.Shader:send("CameraRight", {Right.Px, Right.Py, Right.Pz})
    ShaderModule.Shader:send("CameraUp", {Up.Px, Up.Py, Up.Pz})
    ShaderModule.Shader:send("Resolution", {love.graphics.getWidth(), love.graphics.getHeight()})
    ShaderModule.Shader:send("Fov", math.tan(math.rad(Camera.Fov)))
    if WorldModuleRef then
        local NewTex = WorldModuleRef.GetWorldTexture()
        if NewTex ~= WorldTex then
            WorldTex = NewTex
            WorldTex:setFilter("nearest", "nearest")
            ShaderModule.Shader:send("WorldTex", WorldTex)
        end
        local NewDepth = WorldModuleRef.GetDepthTexture()
        if NewDepth ~= DepthTex then
            DepthTex = NewDepth
            DepthTex:setFilter("linear", "linear")
            ShaderModule.Shader:send("DepthTex", DepthTex)
        end
        local NewNormal = WorldModuleRef.GetNormalAtlasTexture()
        if NewNormal ~= NormalTex then
            NormalTex = NewNormal
            NormalTex:setFilter("linear", "linear")
            ShaderModule.Shader:send("NormalTex", NormalTex)
        end
        local OffX, OffZ = WorldModuleRef.GetOffset()
        ShaderModule.Shader:send("WorldOffset", {OffX, OffZ})

        local Lights = WorldModuleRef.GetLightsLocal(OffX, OffZ, Camera.Px, Camera.Py, Camera.Pz)
        local Count = #Lights
        local PosArray = {}
        local ColArray = {}
        for I = 1, math.min(Count, 32) do
            local L = Lights[I]
            table.insert(PosArray, {L.Lx, L.Ly, L.Lz, L.Range})
            table.insert(ColArray, {L.R, L.G, L.B, L.IsSun and 1.0 or 0.0})
        end
        ShaderModule.Shader:send("LightPos", unpack(SafeUnpack(PosArray)))
        ShaderModule.Shader:send("LightCol", unpack(SafeUnpack(ColArray)))
        ShaderModule.Shader:send("LightCount", math.min(Count, 32))
    end
end

function ShaderModule.SetTargetBlock(BlockX, BlockY, BlockZ, Progress)
    if ShaderModule.Shader then
        if BlockX then
            ShaderModule.Shader:send("TargetBlockPos", {BlockX, BlockY, BlockZ})
            ShaderModule.Shader:send("HasTarget", 1.0)
        else
            ShaderModule.Shader:send("HasTarget", 0.0)
        end
        ShaderModule.Shader:send("BreakProgress", Progress or 0)
    end
end

function ShaderModule.SetEntityData(Entities, OffX, OffZ)
    if not ShaderModule.Shader then return end
    local Count = math.min(#Entities, 50)
    ShaderModule.Shader:send("EntityCount", Count)
    if Count > 0 then
        local PosArray = {}
        local IdArray = {}
        local TimeArray = {}
        for I = 1, Count do
            local E = Entities[I]
            table.insert(PosArray, {E.X - OffX, E.Y, E.Z - OffZ, 0})
            table.insert(IdArray, E.Id * 1.0)
            table.insert(TimeArray, E.TimeOffset)
        end
        ShaderModule.Shader:send("EntityPos", unpack(PosArray))
        ShaderModule.Shader:send("EntityBlockId", unpack(IdArray))
        ShaderModule.Shader:send("EntityTimeOffset", unpack(TimeArray))
    end
end

return ShaderModule