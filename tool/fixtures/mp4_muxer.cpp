// Generates a synchronized H.264/AAC MP4 (or AAC-only M4A when --audio-only is passed)
// from a 44100 Hz 16-bit stereo PCM WAV file + UTF-8 TSV cue list.
// Built cleanly on Windows using inbox Media Foundation (mfreadwrite) and GDI+.

#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif

#include <windows.h>
#include <objidl.h>
#include <algorithm>
namespace Gdiplus {
using std::min;
using std::max;
}
#include <gdiplus.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>
#include <wrl/client.h>

#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

#pragma comment(lib, "mfplat.lib")
#pragma comment(lib, "mfreadwrite.lib")
#pragma comment(lib, "mfuuid.lib")
#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "user32.lib")

using Microsoft::WRL::ComPtr;

namespace {

struct CueLine {
  int64_t startMs = 0;
  int64_t endMs = 0;
  std::wstring text;
};

struct WavData {
  uint32_t sampleRate = 44100;
  uint16_t channels = 2;
  uint16_t bitsPerSample = 16;
  std::vector<uint8_t> pcm;
};

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), &out[0], len);
  return out;
}

bool LoadWav(const std::wstring& path, WavData* out) {
  std::ifstream f(path.c_str(), std::ios::binary);
  if (!f) return false;
  std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
  if (bytes.size() < 44 || std::memcmp(bytes.data(), "RIFF", 4) != 0 || std::memcmp(bytes.data() + 8, "WAVE", 4) != 0) {
    return false;
  }
  size_t pos = 12;
  bool foundFmt = false;
  bool foundData = false;
  while (pos + 8 <= bytes.size()) {
    uint32_t chunkSize = 0;
    std::memcpy(&chunkSize, bytes.data() + pos + 4, 4);
    if (std::memcmp(bytes.data() + pos, "fmt ", 4) == 0 && pos + 8 + 16 <= bytes.size()) {
      std::memcpy(&out->channels, bytes.data() + pos + 10, 2);
      std::memcpy(&out->sampleRate, bytes.data() + pos + 12, 4);
      std::memcpy(&out->bitsPerSample, bytes.data() + pos + 22, 2);
      foundFmt = true;
    } else if (std::memcmp(bytes.data() + pos, "data", 4) == 0) {
      size_t avail = std::min<size_t>(chunkSize, bytes.size() - (pos + 8));
      out->pcm.assign(bytes.begin() + pos + 8, bytes.begin() + pos + 8 + avail);
      foundData = true;
    }
    pos += 8 + chunkSize + (chunkSize & 1U);
  }
  return foundFmt && foundData && out->bitsPerSample == 16;
}

std::vector<CueLine> LoadCues(const std::wstring& path) {
  std::vector<CueLine> cues;
  if (path.empty() || path == L"-") return cues;
  std::ifstream f(path.c_str(), std::ios::binary);
  if (!f) return cues;
  std::string line;
  while (std::getline(f, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.empty()) continue;
    std::stringstream ss(line);
    std::string a, b, c;
    if (!std::getline(ss, a, '\t')) continue;
    if (!std::getline(ss, b, '\t')) continue;
    std::getline(ss, c);
    CueLine cue;
    cue.startMs = _atoi64(a.c_str());
    cue.endMs = _atoi64(b.c_str());
    cue.text = Utf8ToWide(c);
    cues.push_back(cue);
  }
  return cues;
}

std::wstring FormatClock(int64_t ms) {
  int64_t totalSec = ms / 1000;
  int64_t m = totalSec / 60;
  int64_t s = totalSec % 60;
  wchar_t buf[32];
  swprintf_s(buf, L"%02lld:%02lld", m, s);
  return buf;
}

void RenderFrameRgb32(
    uint32_t width,
    uint32_t height,
    const std::wstring& title,
    const std::wstring& subtitle,
    int64_t curMs,
    int64_t totalMs,
    std::vector<uint8_t>* outPixels) {
  outPixels->resize(static_cast<size_t>(width) * height * 4);
  Gdiplus::Bitmap bmp(
      static_cast<INT>(width),
      static_cast<INT>(height),
      static_cast<INT>(width * 4),
      PixelFormat32bppRGB,
      outPixels->data());
  Gdiplus::Graphics g(&bmp);
  g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
  g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);

  Gdiplus::LinearGradientBrush bgBrush(
      Gdiplus::Point(0, 0),
      Gdiplus::Point(static_cast<INT>(width), static_cast<INT>(height)),
      Gdiplus::Color(255, 19, 25, 42),
      Gdiplus::Color(255, 12, 16, 26));
  g.FillRectangle(&bgBrush, 0, 0, static_cast<INT>(width), static_cast<INT>(height));

  Gdiplus::Pen borderPen(Gdiplus::Color(40, 255, 255, 255), 1.0f);
  g.DrawRectangle(&borderPen, 16, 16, static_cast<INT>(width) - 32, static_cast<INT>(height) - 32);

  Gdiplus::FontFamily sans(L"Segoe UI");
  Gdiplus::Font titleFont(&sans, 14.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::Font subFont(&sans, 20.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::Font monoFont(&sans, 12.0f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);

  Gdiplus::SolidBrush mutedBrush(Gdiplus::Color(200, 175, 185, 210));
  Gdiplus::SolidBrush accentBrush(Gdiplus::Color(255, 43, 78, 255));
  Gdiplus::SolidBrush whiteBrush(Gdiplus::Color(255, 248, 247, 244));

  g.DrawString(title.c_str(), -1, &titleFont, Gdiplus::PointF(32.0f, 32.0f), &mutedBrush);
  std::wstring clockStr = FormatClock(curMs) + L" / " + FormatClock(totalMs);
  g.DrawString(clockStr.c_str(), -1, &monoFont, Gdiplus::PointF(static_cast<float>(width) - 122.0f, 34.0f), &mutedBrush);

  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  Gdiplus::RectF subRect(40.0f, 92.0f, static_cast<float>(width) - 80.0f, static_cast<float>(height) - 160.0f);
  std::wstring displaySub = subtitle.empty() ? L"(Listening Track - No Captions)" : subtitle;
  g.DrawString(displaySub.c_str(), -1, &subFont, subRect, &fmt, &whiteBrush);

  // Subtle progress bar near bottom
  float barX = 32.0f;
  float barY = static_cast<float>(height) - 42.0f;
  float barW = static_cast<float>(width) - 64.0f;
  float frac = totalMs > 0 ? std::min(1.0f, std::max(0.0f, static_cast<float>(curMs) / static_cast<float>(totalMs))) : 0.0f;
  Gdiplus::SolidBrush trackBrush(Gdiplus::Color(55, 255, 255, 255));
  g.FillRectangle(&trackBrush, barX, barY, barW, 4.0f);
  g.FillRectangle(&accentBrush, barX, barY, barW * frac, 4.0f);
}

HRESULT WriteSampleBytes(
    IMFSinkWriter* writer,
    DWORD streamIndex,
    const uint8_t* data,
    DWORD byteCount,
    LONGLONG sampleTimeHns,
    LONGLONG sampleDurationHns) {
  ComPtr<IMFMediaBuffer> buf;
  HRESULT hr = MFCreateMemoryBuffer(byteCount, &buf);
  if (FAILED(hr)) return hr;
  BYTE* pData = nullptr;
  hr = buf->Lock(&pData, nullptr, nullptr);
  if (FAILED(hr)) return hr;
  std::memcpy(pData, data, byteCount);
  buf->Unlock();
  buf->SetCurrentLength(byteCount);

  ComPtr<IMFSample> sample;
  hr = MFCreateSample(&sample);
  if (FAILED(hr)) return hr;
  hr = sample->AddBuffer(buf.Get());
  if (FAILED(hr)) return hr;
  hr = sample->SetSampleTime(sampleTimeHns);
  if (FAILED(hr)) return hr;
  hr = sample->SetSampleDuration(sampleDurationHns);
  if (FAILED(hr)) return hr;
  return writer->WriteSample(streamIndex, sample.Get());
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  if (argc < 5) {
    std::wcerr << L"Usage: mp4_muxer.exe <in.wav> <cues.tsv|-> <title> <out.mp4|.m4a> [--audio-only]\n";
    return 2;
  }

  const std::wstring wavPath = argv[1];
  const std::wstring cuesPath = argv[2];
  const std::wstring title = argv[3];
  const std::wstring outPath = argv[4];
  const bool audioOnly = (argc >= 6 && std::wstring(argv[5]) == L"--audio-only");

  WavData wav;
  if (!LoadWav(wavPath, &wav)) {
    std::wcerr << L"Failed to load PCM16 WAV: " << wavPath << L"\n";
    return 3;
  }
  auto cues = LoadCues(cuesPath);

  HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (FAILED(hr)) return 4;
  hr = MFStartup(MF_VERSION, MFSTARTUP_FULL);
  if (FAILED(hr)) {
    CoUninitialize();
    return 5;
  }

  ULONG_PTR gdiplusToken = 0;
  Gdiplus::GdiplusStartupInput gdiStartup;
  Gdiplus::GdiplusStartup(&gdiplusToken, &gdiStartup, nullptr);

  int exitCode = 0;
  {
    ComPtr<IMFAttributes> attrs;
    MFCreateAttributes(&attrs, 2);
    attrs->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);

    ComPtr<IMFSinkWriter> writer;
    hr = MFCreateSinkWriterFromURL(outPath.c_str(), nullptr, attrs.Get(), &writer);
    if (FAILED(hr)) {
      std::wcerr << L"MFCreateSinkWriterFromURL failed hr=0x" << std::hex << hr << L"\n";
      exitCode = 6;
    } else {
      const uint32_t width = 640;
      const uint32_t height = 360;
      const uint32_t fps = 15;
      DWORD videoStream = 0;
      DWORD audioStream = 0;

      if (!audioOnly) {
        ComPtr<IMFMediaType> videoOut;
        MFCreateMediaType(&videoOut);
        videoOut->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
        videoOut->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
        videoOut->SetUINT32(MF_MT_AVG_BITRATE, 600000);
        videoOut->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
        MFSetAttributeSize(videoOut.Get(), MF_MT_FRAME_SIZE, width, height);
        MFSetAttributeRatio(videoOut.Get(), MF_MT_FRAME_RATE, fps, 1);
        MFSetAttributeRatio(videoOut.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
        hr = writer->AddStream(videoOut.Get(), &videoStream);
        if (FAILED(hr)) std::wcerr << L"AddStream(H264) failed hr=0x" << std::hex << hr << L"\n";

        ComPtr<IMFMediaType> videoIn;
        if (SUCCEEDED(hr)) {
          MFCreateMediaType(&videoIn);
          videoIn->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
          videoIn->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
          videoIn->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
          videoIn->SetUINT32(MF_MT_DEFAULT_STRIDE, width * 4);
          MFSetAttributeSize(videoIn.Get(), MF_MT_FRAME_SIZE, width, height);
          MFSetAttributeRatio(videoIn.Get(), MF_MT_FRAME_RATE, fps, 1);
          MFSetAttributeRatio(videoIn.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
          hr = writer->SetInputMediaType(videoStream, videoIn.Get(), nullptr);
          if (FAILED(hr)) std::wcerr << L"SetInputMediaType(RGB32) failed hr=0x" << std::hex << hr << L"\n";
        }
      }

      if (SUCCEEDED(hr)) {
        ComPtr<IMFMediaType> audioOut;
        MFCreateMediaType(&audioOut);
        audioOut->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
        audioOut->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
        audioOut->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
        audioOut->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, wav.sampleRate);
        audioOut->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, wav.channels);
        audioOut->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 16000);
        audioOut->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 0);
        hr = writer->AddStream(audioOut.Get(), &audioStream);
        if (FAILED(hr)) std::wcerr << L"AddStream(AAC) failed hr=0x" << std::hex << hr << L"\n";

        ComPtr<IMFMediaType> audioIn;
        if (SUCCEEDED(hr)) {
          const uint32_t blockAlign = wav.channels * (wav.bitsPerSample / 8);
          MFCreateMediaType(&audioIn);
          audioIn->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
          audioIn->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
          audioIn->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, wav.bitsPerSample);
          audioIn->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, wav.sampleRate);
          audioIn->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, wav.channels);
          audioIn->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, blockAlign);
          audioIn->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, wav.sampleRate * blockAlign);
          hr = writer->SetInputMediaType(audioStream, audioIn.Get(), nullptr);
          if (FAILED(hr)) std::wcerr << L"SetInputMediaType(PCM) failed hr=0x" << std::hex << hr << L"\n";
        }
      }

      if (SUCCEEDED(hr)) {
        hr = writer->BeginWriting();
        if (FAILED(hr)) std::wcerr << L"BeginWriting failed hr=0x" << std::hex << hr << L"\n";
      }
      if (FAILED(hr)) {
        std::wcerr << L"SinkWriter setup/BeginWriting failed hr=0x" << std::hex << hr << L"\n";
        exitCode = 7;
      } else {
        const uint32_t blockAlign = wav.channels * (wav.bitsPerSample / 8);
        const uint64_t totalFramesPcm = wav.pcm.size() / blockAlign;
        const int64_t totalMs = static_cast<int64_t>((totalFramesPcm * 1000ULL) / wav.sampleRate);
        const LONGLONG frameDurHns = 10000000LL / fps;
        const uint64_t videoCount = audioOnly ? 0ULL : static_cast<uint64_t>((totalMs * fps + 999) / 1000);
        const size_t chunkFrames = 2048;
        const size_t chunkBytes = chunkFrames * blockAlign;

        uint64_t videoIdx = 0;
        size_t audioOffset = 0;
        uint64_t audioWrittenFrames = 0;
        std::vector<uint8_t> framePixels;

        while (videoIdx < videoCount || audioOffset < wav.pcm.size()) {
          LONGLONG nextVideoHns = (videoIdx < videoCount)
              ? static_cast<LONGLONG>(videoIdx) * frameDurHns
              : LLONG_MAX;
          LONGLONG nextAudioHns = (audioOffset < wav.pcm.size())
              ? static_cast<LONGLONG>((audioWrittenFrames * 10000000ULL) / wav.sampleRate)
              : LLONG_MAX;

          if (videoIdx < videoCount && nextVideoHns <= nextAudioHns) {
            int64_t curMs = static_cast<int64_t>((videoIdx * 1000ULL) / fps);
            std::wstring activeSub;
            for (const auto& cue : cues) {
              if (curMs >= cue.startMs && curMs <= cue.endMs) {
                activeSub = cue.text;
                break;
              }
            }
            RenderFrameRgb32(width, height, title, activeSub, curMs, totalMs, &framePixels);
            hr = WriteSampleBytes(
                writer.Get(),
                videoStream,
                framePixels.data(),
                static_cast<DWORD>(framePixels.size()),
                nextVideoHns,
                frameDurHns);
            if (FAILED(hr)) {
              std::wcerr << L"WriteSample(video) failed hr=0x" << std::hex << hr << L"\n";
              break;
            }
            ++videoIdx;
          } else if (audioOffset < wav.pcm.size()) {
            size_t takeBytes = std::min(chunkBytes, wav.pcm.size() - audioOffset);
            size_t takeFrames = takeBytes / blockAlign;
            if (takeFrames == 0) break;
            LONGLONG durHns = static_cast<LONGLONG>((takeFrames * 10000000ULL) / wav.sampleRate);
            hr = WriteSampleBytes(
                writer.Get(),
                audioStream,
                wav.pcm.data() + audioOffset,
                static_cast<DWORD>(takeFrames * blockAlign),
                nextAudioHns,
                durHns);
            if (FAILED(hr)) {
              std::wcerr << L"WriteSample(audio) failed hr=0x" << std::hex << hr << L"\n";
              break;
            }
            audioOffset += takeFrames * blockAlign;
            audioWrittenFrames += takeFrames;
          } else {
            break;
          }
        }

        if (SUCCEEDED(hr)) hr = writer->Finalize();
        if (FAILED(hr)) {
          std::wcerr << L"Finalize failed hr=0x" << std::hex << hr << L"\n";
          exitCode = 8;
        }
      }
    }
  }

  Gdiplus::GdiplusShutdown(gdiplusToken);
  MFShutdown();
  CoUninitialize();
  return exitCode;
}
