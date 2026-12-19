export interface TranslationCueInput {
  index: number;
  text: string;
}

export interface TranslationCueOutput {
  index: number;
  text: string;
}

export interface TranslationProvider {
  translateBatch(
    params: {
      sourceLang: string;
      targetLang: string;
      items: TranslationCueInput[];
    },
    signal: AbortSignal,
  ): Promise<TranslationCueOutput[]>;
}

export class TranslationUpstreamError extends Error {
  constructor(
    public readonly statusCode: number,
    message: string,
  ) {
    super(message);
    this.name = 'TranslationUpstreamError';
  }
}

/** OpenAI-compatible structured JSON batch subtitle translator proxy. */
export class OpenAiCompatibleTranslationProvider implements TranslationProvider {
  constructor(
    private readonly apiKey: string | undefined,
    private readonly endpointUrl = 'https://api.openai.com/v1/chat/completions',
    private readonly model = 'gpt-4o-mini',
    private readonly fetchImpl: typeof fetch = fetch,
  ) {}

  isConfigured(): boolean {
    return Boolean(this.apiKey && this.apiKey.trim().length > 0);
  }

  async translateBatch(
    params: {
      sourceLang: string;
      targetLang: string;
      items: TranslationCueInput[];
    },
    signal: AbortSignal,
  ): Promise<TranslationCueOutput[]> {
    if (!this.isConfigured()) {
      throw new TranslationUpstreamError(
        503,
        'Translation service not configured on gateway',
      );
    }

    const resp = await this.fetchImpl(this.endpointUrl, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${this.apiKey!}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: this.model,
        temperature: 0.2,
        response_format: { type: 'json_object' },
        messages: [
          {
            role: 'system',
            content:
              `Translate subtitle lines accurately from ${params.sourceLang} to ` +
              `${params.targetLang}. Preserve every index verbatim. ` +
              `Respond strictly as JSON: {"translations":[{"index":number,"text":string}]}.`,
          },
          {
            role: 'user',
            content: JSON.stringify({ items: params.items }),
          },
        ],
      }),
      signal,
    });

    if (!resp.ok) {
      throw new TranslationUpstreamError(
        resp.status,
        `Upstream translation returned HTTP ${resp.status}`,
      );
    }

    const data = (await resp.json()) as {
      choices?: Array<{ message?: { content?: string } }>;
    };
    const rawContent = data.choices?.[0]?.message?.content;
    if (!rawContent) {
      throw new TranslationUpstreamError(502, 'Empty translation response');
    }

    const parsed = JSON.parse(rawContent) as {
      translations?: Array<{ index?: unknown; text?: unknown }>;
    };
    if (!Array.isArray(parsed.translations)) {
      throw new TranslationUpstreamError(502, 'Invalid translation payload shape');
    }

    const byIndex = new Map<number, string>();
    for (const row of parsed.translations) {
      if (typeof row.index === 'number' && typeof row.text === 'string') {
        byIndex.set(row.index, row.text);
      }
    }

    return params.items.map((item) => ({
      index: item.index,
      text: byIndex.get(item.index) ?? item.text,
    }));
  }
}
