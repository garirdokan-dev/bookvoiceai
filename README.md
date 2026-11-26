# BookVoice AI

Upload a PDF or photos of book pages, extract **Bengali and English** text with OCR, read it beside the original page, fix OCR mistakes, and listen with natural AI voices.

Built with Next.js 15 (App Router), TypeScript, Tailwind CSS 4, Radix-based shadcn-style components, Supabase (Postgres, Auth, Storage, RLS), Mozilla PDF.js, Sharp, Google Cloud Vision, Tesseract.js and Google Cloud Text-to-Speech.

---

## What works

| Area | Details |
| --- | --- |
| Accounts | Sign up, log in, forgot password, reset password, protected routes |
| Library | Dashboard (stats, continue reading, recently read/uploaded), library with search, sort and pagination |
| Upload | One PDF (≤100 MB) or many JPG/PNG/WebP images (≤20 MB each, ≤500 pages), drag and drop, preview, reorder, remove, progress, resumable retry |
| PDF analysis | In the browser with PDF.js (web worker): pages with real text are stored directly; scanned pages are rendered to images for OCR; garbled legacy Bengali fonts (SutonnyMJ/Bijoy) are detected and sent to OCR; "Always use OCR" switch |
| OCR | Google Cloud Vision `DOCUMENT_TEXT_DETECTION` with `bn`/`en` hints, paragraph rebuild and two-column reading order; Tesseract.js (`ben+eng`) fallback with bundled language data; Sharp fixes rotation and normalises images; job queue with retry |
| Reader | Split screen: original page (zoom, fit width, full screen, thumbnails) and text (font size, line height, sans/serif, paper/sepia/night themes); Page / Split / Text views for mobile |
| Editing | Edit any page's text; empty or failed pages can be typed in; re-run OCR per page |
| Audio | Google TTS MP3, Bengali and English male and female voices with preview; each paragraph's language picks the voice; paragraph queue with prefetch, auto-advance, 0.5x to 2x, volume, lock-screen controls; current paragraph highlighted and kept in view |
| Caching | Audio cached by SHA-256 of voice + text, so the same paragraph is never paid for twice; speed is applied in the browser so one file serves every speed |
| Reading tools | Bookmarks, colour highlights, search inside the book, automatic progress saving (page, paragraph, playback position) |
| Security | RLS on every table, private buckets scoped to `<user_id>/…`, signed URLs, server-only Google credentials, Zod validation, rate limits, CSP and security headers |

---

## 1. Local setup

```bash
npm install
cp .env.example .env.local   # then fill in the values (see below)
npm run dev                  # http://localhost:3000
```

### 2. Supabase

1. Create a project at [supabase.com](https://supabase.com) (free tier is fine).
2. **Project Settings → API**: copy the Project URL, the `anon` key and the `service_role` key into `.env.local`.
3. **SQL Editor**: paste and run [`supabase/migrations/20261126000000_initial_schema.sql`](supabase/migrations/20261126000000_initial_schema.sql).
   It creates the tables, indexes, RLS policies, the sign-up trigger and the four private storage buckets. It is safe to run again.
   (With the Supabase CLI: `supabase link` then `supabase db push`.)
4. **Authentication → URL Configuration**
   - Site URL: `http://localhost:3000` (later your Vercel URL)
   - Redirect URLs: `http://localhost:3000/auth/callback`, `https://YOUR-DOMAIN/auth/callback`, and the same for `/auth/confirm`
5. Optional, for email links that work on a different device than the one that requested them: in **Authentication → Email Templates**, change the links to
   - Confirm signup: `{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email&next=/dashboard`
   - Reset password: `{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=recovery&next=/reset-password`
6. Optional: **Authentication → Providers → Email**: turn off "Confirm email" while testing to log in right after sign-up.

### 3. Google Cloud (OCR and voices)

Without this step the app still works: OCR falls back to Tesseract.js and the player shows "Audio needs Google Cloud credentials".

1. Create a project at [console.cloud.google.com](https://console.cloud.google.com) and enable billing.
2. Enable **Cloud Vision API** and **Cloud Text-to-Speech API**.
3. **IAM → Service Accounts → Create**. No roles are needed for these two APIs. Open it → **Keys → Add key → JSON**.
4. Put the whole JSON on one line in `GOOGLE_SERVICE_ACCOUNT_JSON` (or base64-encode it). This variable is read only on the server.

Costs to expect (check Google's current pricing): Vision document OCR is billed per page after a free monthly allowance; WaveNet/Neural2 voices are billed per million characters after a free allowance. Audio caching means each paragraph is synthesised once per voice.

### 4. Environment variables

| Variable | Where | Purpose |
| --- | --- | --- |
| `NEXT_PUBLIC_SITE_URL` | public | Base URL for auth email links |
| `NEXT_PUBLIC_SUPABASE_URL` | public | Supabase project URL |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | public | Supabase anon key (safe in the browser; RLS protects data) |
| `SUPABASE_SERVICE_ROLE_KEY` | **server only** | Used by the OCR/TTS workers to write results |
| `GOOGLE_SERVICE_ACCOUNT_JSON` | **server only** | Google Vision + TTS credentials |
| `GOOGLE_CLOUD_API_KEY` | **server only** | Optional alternative to the service account |
| `OCR_PROVIDER` | server | `auto` (default), `google` or `tesseract` |
| `ENABLE_TESSERACT_FALLBACK` | server | `true` (default) to fall back when Vision is unavailable |
| `MAX_UPLOAD_MB` | server | Upload limit (bucket limits in the migration also apply) |

---

## Deploying to Vercel

1. Push this repository to GitHub and **Import** it in Vercel.
2. Add every variable from the table above in **Project → Settings → Environment Variables** (`NEXT_PUBLIC_SITE_URL` = your Vercel URL).
3. Deploy. Then add the Vercel URL to Supabase **Site URL** and **Redirect URLs**.

Notes:
- OCR (`/api/books/[id]/process`) and TTS (`/api/tts/generate`) set `maxDuration = 60`. Each OCR call processes a few pages and the reader keeps calling until the book is done, so large books never hit the time limit.
- Uploads go straight from the browser to Supabase Storage, so Vercel's 4.5 MB request limit does not apply to book files.
- Rate limiting is in-memory per server instance. For strict limits across many instances, swap `src/lib/utils/rate-limit.ts` for Upstash Redis or similar.

---

## How it works

```
Browser                                   Next.js (server)                       Supabase / Google
───────                                   ────────────────                       ─────────────────
Upload page ── POST /api/books/upload ──▶ create book (+ page rows)  ──────────▶ Postgres (RLS)
          └── PUT file ─────────────────────────────────────────────────────────▶ Storage <uid>/<book>/…
PDF.js: text layer? yes → POST /api/books/[id]/pages (text) → paragraphs ──────▶ extracted_text
                    no  → render page JPEG → Storage, register page
          └── POST /api/books/[id]/finalize → queue processing_jobs (service role)
Reader ── POST /api/books/[id]/process (loop) → claim job → Sharp → Vision/Tesseract → paragraphs
      └── POST /api/tts/generate {paragraphId} → cache hit? signed URL : Google TTS → MP3 → Storage
```

### Project structure

```
src/
  app/
    (marketing)/          landing page
    (auth)/               login, signup, forgot-password, reset-password
    (app)/                dashboard, library, upload, settings (sidebar layout)
    reader/[bookId]/      split-screen reader
    auth/callback|confirm email link handlers
    api/                  books, pages, tts, audio, bookmarks, highlights, reading-progress, settings
  components/
    ui/ layout/ brand/ marketing/ auth/ dashboard/ books/ upload/ reader/ audio-player/ settings/
  hooks/                  use-book-upload, use-audio-queue, use-book-processing, use-pdf-document, …
  lib/
    supabase/ env/ auth/ api/ validation/ storage/
    pdf/ image/ ocr/ tts/ google/ jobs/ text/ settings/ utils/
  services/               server data access (books, pages, reader, tts)
  types/                  database + domain types
supabase/
  migrations/             schema, RLS, buckets
  tests/                  migration + RLS isolation test (plain Postgres)
tests/                    unit tests (Vitest)
```

### API

| Method | Path | Purpose |
| --- | --- | --- |
| POST | `/api/books/upload` | Create a book and get storage paths |
| GET | `/api/books` | List books (`q`, `page`, `pageSize`, `sort`) |
| GET / PATCH / DELETE | `/api/books/[id]` | Details + signed PDF URL / rename / delete with files |
| GET / POST | `/api/books/[id]/pages` | Pages with paragraphs / register analysed PDF pages |
| POST | `/api/books/[id]/finalize` | Finish upload, queue OCR |
| POST | `/api/books/[id]/process` | Run a batch of OCR jobs (`{ retryFailed }`) |
| GET | `/api/books/[id]/search?q=` | Search text in a book |
| PATCH | `/api/pages/[id]/text` | Save edited paragraphs |
| POST | `/api/pages/[id]/ocr` | Re-run OCR for a page |
| POST | `/api/tts/generate` | Audio for one paragraph (cached) |
| POST | `/api/tts/preview` | Voice sample |
| GET | `/api/tts/voices` | Supported voices |
| GET | `/api/audio/[id]` | Redirect to a fresh signed audio URL |
| GET / POST | `/api/bookmarks`, DELETE / PATCH `/api/bookmarks/[id]` | Bookmarks |
| GET / POST | `/api/highlights`, DELETE `/api/highlights/[id]` | Highlights |
| PATCH | `/api/reading-progress` | Save position |
| GET | `/api/reading-progress/[bookId]` | Load position |
| GET / PATCH | `/api/settings` | User settings |

---

## Testing

```bash
npm run lint        # ESLint
npm run typecheck   # TypeScript
npm test            # Vitest unit tests (text, OCR layout, TTS chunking, validation)
npm run test:db     # applies the migration to a temporary Postgres and checks RLS isolation
npm run build
```

`npm run test:db` needs PostgreSQL binaries (`initdb`, `pg_ctl`, `psql`); set `PGBIN` if they are not on `PATH`.

## Known limits

- OCR quality depends on the scan. Always review text before relying on it; every page is editable.
- Google's Bengali voices are `bn-IN`. Bangladeshi-accent voices are not offered by Google TTS at the moment.
- Tesseract.js is slower than Vision (several seconds per page) and less accurate on Bengali.

## Ready for later

The schema and services keep text per paragraph with language tags, which is the base for summaries, Q&A, translation, chapter detection, export and offline/PWA support.
