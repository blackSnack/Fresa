import { z } from 'zod';

export const SubtitleProviderNameSchema = z.enum([
  'opensubtitles',
  'subdl',
  'assrt',
]);

export type SubtitleProviderName = z.infer<typeof SubtitleProviderNameSchema>;

export const SubtitleSearchRequestSchema = z.object({
  query: z.string().trim().min(1, 'query is required').max(200),
  language: z.string().trim().min(2).max(16).optional(),
  season: z.number().int().min(1).max(100).optional(),
  episode: z.number().int().min(1).max(1000).optional(),
  limit: z.number().int().min(1).max(50).optional().default(20),
});

export type SubtitleSearchRequest = z.infer<typeof SubtitleSearchRequestSchema>;

export const SubtitleDownloadRequestSchema = z.object({
  provider: SubtitleProviderNameSchema,
  downloadToken: z.string().trim().min(1, 'downloadToken is required').max(1024),
  fileName: z.string().trim().max(255).optional(),
});

export type SubtitleDownloadRequest = z.infer<typeof SubtitleDownloadRequestSchema>;

export const TranslateItemSchema = z.object({
  index: z.number().int().min(0),
  text: z.string().min(1).max(2000),
});

export const TranslateRequestSchema = z
  .object({
    sourceLang: z.string().trim().min(2).max(16),
    targetLang: z.string().trim().min(2).max(16),
    items: z.array(TranslateItemSchema).min(1).max(50),
  })
  .superRefine((val, ctx) => {
    let totalChars = 0;
    const seen = new Set<number>();
    for (let i = 0; i < val.items.length; i++) {
      const item = val.items[i];
      totalChars += item.text.length;
      if (seen.has(item.index)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['items', i, 'index'],
          message: `Duplicate cue index: ${item.index}`,
        });
      }
      seen.add(item.index);
    }
    if (totalChars > 20000) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['items'],
        message: 'Total batch text exceeds 20,000 characters',
      });
    }
  });

export type TranslateRequest = z.infer<typeof TranslateRequestSchema>;
