import { MAX_SUBTITLE_BYTES } from '../kv_cache.js';
import type { SubtitleProviderName, SubtitleSearchRequest } from '../schemas.js';

export interface SubtitleSearchItem {
  id: string;
  provider: SubtitleProviderName;
  title: string;
  language: string;
  format: string;
  downloadCount: number;
  releaseName: string;
  downloadToken: string;
}

export interface SubtitleDownloadPayload {
  fileName: string;
  format: string;
  bytes: Uint8Array;
}

export class SubtitlePayloadTooLargeError extends Error {
  constructor(size: number) {
    super(`Subtitle payload exceeds limit (${size} > ${MAX_SUBTITLE_BYTES} bytes)`);
    this.name = 'SubtitlePayloadTooLargeError';
  }
}

export class UpstreamProviderError extends Error {
  constructor(
    public readonly provider: SubtitleProviderName,
    public readonly statusCode: number,
    message: string,
  ) {
    super(message);
    this.name = 'UpstreamProviderError';
  }
}

export interface SubtitleProvider {
  readonly name: SubtitleProviderName;
  isConfigured(): boolean;
  search(
    req: SubtitleSearchRequest,
    signal: AbortSignal,
  ): Promise<SubtitleSearchItem[]>;
  download(
    downloadToken: string,
    fileNameHint: string | undefined,
    signal: AbortSignal,
  ): Promise<SubtitleDownloadPayload>;
}

function readCappedBody(res: Response): Promise<Uint8Array> {
  const lenHeader = res.headers.get('content-length');
  if (lenHeader) {
    const parsed = Number.parseInt(lenHeader, 10);
    if (Number.isFinite(parsed) && parsed > MAX_SUBTITLE_BYTES) {
      throw new SubtitlePayloadTooLargeError(parsed);
    }
  }
  return res.arrayBuffer().then((buf) => {
    const bytes = new Uint8Array(buf);
    if (bytes.byteLength > MAX_SUBTITLE_BYTES) {
      throw new SubtitlePayloadTooLargeError(bytes.byteLength);
    }
    return bytes;
  });
}

function inferFormat(fileName: string): string {
  const lower = fileName.trim().toLowerCase();
  for (const ext of ['srt', 'ass', 'ssa', 'vtt', 'lrc', 'smi']) {
    if (lower.endsWith(`.${ext}`)) return ext;
  }
  return 'srt';
}

export class OpenSubtitlesProvider implements SubtitleProvider {
  readonly name: SubtitleProviderName = 'opensubtitles';
  private static readonly BASE = 'https://api.opensubtitles.com/api/v1';

  constructor(
    private readonly apiKey: string | undefined,
    private readonly fetchImpl: typeof fetch = fetch,
  ) {}

  isConfigured(): boolean {
    return Boolean(this.apiKey && this.apiKey.trim().length > 0);
  }

  async search(
    req: SubtitleSearchRequest,
    signal: AbortSignal,
  ): Promise<SubtitleSearchItem[]> {
    if (!this.isConfigured()) return [];
    const params = new URLSearchParams({ query: req.query });
    if (req.language) params.set('languages', req.language);
    if (req.season !== undefined) params.set('season_number', String(req.season));
    if (req.episode !== undefined) params.set('episode_number', String(req.episode));

    const resp = await this.fetchImpl(
      `${OpenSubtitlesProvider.BASE}/subtitles?${params.toString()}`,
      {
        method: 'GET',
        headers: {
          'Api-Key': this.apiKey!,
          Accept: 'application/json',
          'User-Agent': 'EchoSpeakGateway/0.2',
        },
        signal,
      },
    );
    if (!resp.ok) {
      throw new UpstreamProviderError(
        this.name,
        resp.status,
        `OpenSubtitles search returned HTTP ${resp.status}`,
      );
    }
    const json = (await resp.json()) as {
      data?: Array<{
        id?: string;
        attributes?: {
          language?: string;
          download_count?: number;
          release?: string;
          files?: Array<{ file_id?: number; file_name?: string }>;
        };
      }>;
    };

    const items: SubtitleSearchItem[] = [];
    for (const row of json.data ?? []) {
      const attrs = row.attributes ?? {};
      const file = attrs.files?.[0];
      if (!file?.file_id) continue;
      const fileName = file.file_name || attrs.release || `opensub_${file.file_id}.srt`;
      items.push({
        id: String(row.id ?? file.file_id),
        provider: this.name,
        title: fileName,
        language: attrs.language ?? req.language ?? 'en',
        format: inferFormat(fileName),
        downloadCount: attrs.download_count ?? 0,
        releaseName: attrs.release ?? fileName,
        downloadToken: String(file.file_id),
      });
    }
    return items.slice(0, req.limit);
  }

  async download(
    downloadToken: string,
    fileNameHint: string | undefined,
    signal: AbortSignal,
  ): Promise<SubtitleDownloadPayload> {
    if (!this.isConfigured()) {
      throw new UpstreamProviderError(this.name, 503, 'OpenSubtitles not configured');
    }
    const metaResp = await this.fetchImpl(`${OpenSubtitlesProvider.BASE}/download`, {
      method: 'POST',
      headers: {
        'Api-Key': this.apiKey!,
        'Content-Type': 'application/json',
        Accept: 'application/json',
        'User-Agent': 'EchoSpeakGateway/0.2',
      },
      body: JSON.stringify({ file_id: Number(downloadToken) || downloadToken }),
      signal,
    });
    if (!metaResp.ok) {
      throw new UpstreamProviderError(
        this.name,
        metaResp.status,
        `OpenSubtitles download link returned HTTP ${metaResp.status}`,
      );
    }
    const meta = (await metaResp.json()) as {
      link?: string;
      file_name?: string;
    };
    if (!meta.link || !meta.link.startsWith('https://')) {
      throw new UpstreamProviderError(this.name, 502, 'Invalid subtitle link');
    }
    const fileResp = await this.fetchImpl(meta.link, { method: 'GET', signal });
    if (!fileResp.ok) {
      throw new UpstreamProviderError(
        this.name,
        fileResp.status,
        `OpenSubtitles file fetch returned HTTP ${fileResp.status}`,
      );
    }
    const bytes = await readCappedBody(fileResp);
    const fileName = fileNameHint || meta.file_name || 'subtitle.srt';
    return {
      fileName,
      format: inferFormat(fileName),
      bytes,
    };
  }
}

export class SubDlProvider implements SubtitleProvider {
  readonly name: SubtitleProviderName = 'subdl';
  private static readonly BASE = 'https://api.subdl.com/api/v1';

  constructor(
    private readonly apiKey: string | undefined,
    private readonly fetchImpl: typeof fetch = fetch,
  ) {}

  isConfigured(): boolean {
    return Boolean(this.apiKey && this.apiKey.trim().length > 0);
  }

  async search(
    req: SubtitleSearchRequest,
    signal: AbortSignal,
  ): Promise<SubtitleSearchItem[]> {
    if (!this.isConfigured()) return [];
    const params = new URLSearchParams({
      api_key: this.apiKey!,
      film_name: req.query,
    });
    if (req.language) params.set('languages', req.language);
    if (req.season !== undefined) params.set('season_number', String(req.season));
    if (req.episode !== undefined) params.set('episode_number', String(req.episode));

    const resp = await this.fetchImpl(
      `${SubDlProvider.BASE}/subtitles?${params.toString()}`,
      { method: 'GET', signal },
    );
    if (!resp.ok) {
      throw new UpstreamProviderError(
        this.name,
        resp.status,
        `SubDL search returned HTTP ${resp.status}`,
      );
    }
    const json = (await resp.json()) as {
      subtitles?: Array<{
        sd_id?: number;
        release_name?: string;
        lang?: string;
        url?: string;
      }>;
    };
    const items: SubtitleSearchItem[] = [];
    for (const s of json.subtitles ?? []) {
      if (!s.url) continue;
      const release = s.release_name || 'subdl_subtitle.srt';
      items.push({
        id: String(s.sd_id ?? s.url),
        provider: this.name,
        title: release,
        language: s.lang ?? req.language ?? 'en',
        format: inferFormat(release),
        downloadCount: 0,
        releaseName: release,
        downloadToken: s.url,
      });
    }
    return items.slice(0, req.limit);
  }

  async download(
    downloadToken: string,
    fileNameHint: string | undefined,
    signal: AbortSignal,
  ): Promise<SubtitleDownloadPayload> {
    if (!this.isConfigured()) {
      throw new UpstreamProviderError(this.name, 503, 'SubDL not configured');
    }
    const cleanPath = downloadToken.startsWith('/')
      ? downloadToken
      : `/${downloadToken}`;
    const resp = await this.fetchImpl(`https://dl.subdl.com${cleanPath}`, {
      method: 'GET',
      signal,
    });
    if (!resp.ok) {
      throw new UpstreamProviderError(
        this.name,
        resp.status,
        `SubDL download returned HTTP ${resp.status}`,
      );
    }
    const bytes = await readCappedBody(resp);
    const fileName = fileNameHint || 'subdl_subtitle.srt';
    return {
      fileName,
      format: inferFormat(fileName),
      bytes,
    };
  }
}

export class AssrtProvider implements SubtitleProvider {
  readonly name: SubtitleProviderName = 'assrt';
  private static readonly BASE = 'https://api.assrt.net/v1';

  constructor(
    private readonly token: string | undefined,
    private readonly fetchImpl: typeof fetch = fetch,
  ) {}

  isConfigured(): boolean {
    return Boolean(this.token && this.token.trim().length > 0);
  }

  async search(
    req: SubtitleSearchRequest,
    signal: AbortSignal,
  ): Promise<SubtitleSearchItem[]> {
    if (!this.isConfigured()) return [];
    const params = new URLSearchParams({
      token: this.token!,
      q: req.query,
      cnt: String(req.limit),
    });
    const resp = await this.fetchImpl(
      `${AssrtProvider.BASE}/sub/search?${params.toString()}`,
      { method: 'GET', signal },
    );
    if (!resp.ok) {
      throw new UpstreamProviderError(
        this.name,
        resp.status,
        `Assrt search returned HTTP ${resp.status}`,
      );
    }
    const json = (await resp.json()) as {
      sub?: {
        subs?: Array<{
          id?: number;
          native_name?: string;
          videoname?: string;
          subtype?: string;
        }>;
      };
    };
    const items: SubtitleSearchItem[] = [];
    for (const s of json.sub?.subs ?? []) {
      if (!s.id) continue;
      const title = s.native_name || s.videoname || `assrt_${s.id}.srt`;
      items.push({
        id: String(s.id),
        provider: this.name,
        title,
        language: req.language ?? 'zh',
        format: inferFormat(s.subtype ? `f.${s.subtype}` : title),
        downloadCount: 0,
        releaseName: s.videoname ?? title,
        downloadToken: String(s.id),
      });
    }
    return items.slice(0, req.limit);
  }

  async download(
    downloadToken: string,
    fileNameHint: string | undefined,
    signal: AbortSignal,
  ): Promise<SubtitleDownloadPayload> {
    if (!this.isConfigured()) {
      throw new UpstreamProviderError(this.name, 503, 'Assrt not configured');
    }
    const params = new URLSearchParams({
      token: this.token!,
      id: downloadToken,
    });
    const detailResp = await this.fetchImpl(
      `${AssrtProvider.BASE}/sub/detail?${params.toString()}`,
      { method: 'GET', signal },
    );
    if (!detailResp.ok) {
      throw new UpstreamProviderError(
        this.name,
        detailResp.status,
        `Assrt detail returned HTTP ${detailResp.status}`,
      );
    }
    const detail = (await detailResp.json()) as {
      sub?: {
        subs?: Array<{
          url?: string;
          filename?: string;
          filelist?: Array<{ url?: string; f?: string }>;
        }>;
      };
    };
    const first = detail.sub?.subs?.[0];
    const directSub = first?.filelist?.find(
      (entry) =>
        entry.url?.startsWith('https://') &&
        entry.f !== undefined &&
        /\.(srt|ass|ssa|vtt|lrc|smi)$/i.test(entry.f),
    );
    const chosenUrl = directSub?.url ?? first?.url;
    const chosenName = directSub?.f ?? fileNameHint ?? first?.filename ?? 'assrt_subtitle.srt';
    if (!chosenUrl || !chosenUrl.startsWith('https://')) {
      throw new UpstreamProviderError(this.name, 502, 'Invalid Assrt download URL');
    }
    const fileResp = await this.fetchImpl(chosenUrl, { method: 'GET', signal });
    if (!fileResp.ok) {
      throw new UpstreamProviderError(
        this.name,
        fileResp.status,
        `Assrt file fetch returned HTTP ${fileResp.status}`,
      );
    }
    const bytes = await readCappedBody(fileResp);
    return {
      fileName: chosenName,
      format: inferFormat(chosenName),
      bytes,
    };
  }
}
