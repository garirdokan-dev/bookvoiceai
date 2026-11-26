-- BookVoice AI: initial schema
-- Tables, indexes, constraints, Row Level Security, storage buckets and policies.
-- Run in the Supabase SQL editor, or with `supabase db push`.

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
do $$ begin
  create type public.book_source_type as enum ('pdf', 'images');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.processing_status as enum ('pending', 'uploading', 'processing', 'ready', 'partial', 'failed');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.page_ocr_status as enum ('pending', 'queued', 'processing', 'completed', 'failed', 'skipped');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.generation_status as enum ('pending', 'generating', 'ready', 'failed');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.job_type as enum ('ocr_page', 'tts_paragraph');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.job_status as enum ('queued', 'running', 'completed', 'failed', 'cancelled');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.text_language as enum ('bn', 'en', 'mixed', 'unknown');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text check (char_length(full_name) <= 120),
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- books
-- ---------------------------------------------------------------------------
create table if not exists public.books (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 300),
  author text check (char_length(author) <= 200),
  source_type public.book_source_type not null,
  file_path text,
  file_size_bytes bigint check (file_size_bytes >= 0),
  cover_path text,
  total_pages integer not null default 0 check (total_pages >= 0 and total_pages <= 5000),
  language public.text_language not null default 'unknown',
  processing_status public.processing_status not null default 'pending',
  processing_error text,
  processed_pages integer not null default 0 check (processed_pages >= 0),
  last_opened_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists books_user_created_idx on public.books (user_id, created_at desc);
create index if not exists books_user_opened_idx on public.books (user_id, last_opened_at desc nulls last);
create index if not exists books_title_search_idx on public.books using gin (to_tsvector('simple', title));

-- ---------------------------------------------------------------------------
-- book_pages
-- ---------------------------------------------------------------------------
create table if not exists public.book_pages (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references public.books (id) on delete cascade,
  page_number integer not null check (page_number >= 1),
  image_path text,
  thumbnail_path text,
  width integer,
  height integer,
  extracted_text text,
  has_text_layer boolean not null default false,
  ocr_status public.page_ocr_status not null default 'pending',
  ocr_engine text check (ocr_engine in ('pdf-text', 'google-vision', 'tesseract', 'manual')),
  ocr_confidence real check (ocr_confidence between 0 and 1),
  ocr_error text,
  is_edited boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (book_id, page_number)
);

create index if not exists book_pages_book_idx on public.book_pages (book_id, page_number);
create index if not exists book_pages_status_idx on public.book_pages (book_id, ocr_status);

-- ---------------------------------------------------------------------------
-- extracted_text: paragraphs per page, in reading order
-- ---------------------------------------------------------------------------
create table if not exists public.extracted_text (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references public.books (id) on delete cascade,
  page_id uuid not null references public.book_pages (id) on delete cascade,
  paragraph_index integer not null check (paragraph_index >= 0),
  text text not null check (char_length(text) <= 20000),
  language public.text_language not null default 'unknown',
  is_edited boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (page_id, paragraph_index)
);

create index if not exists extracted_text_book_idx on public.extracted_text (book_id, page_id, paragraph_index);
create index if not exists extracted_text_search_idx on public.extracted_text using gin (to_tsvector('simple', text));

-- ---------------------------------------------------------------------------
-- audio_files: cached TTS output
-- ---------------------------------------------------------------------------
create table if not exists public.audio_files (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  page_id uuid references public.book_pages (id) on delete cascade,
  paragraph_id uuid references public.extracted_text (id) on delete set null,
  text_hash text not null check (char_length(text_hash) = 64),
  voice_name text not null,
  language text not null,
  speaking_rate real not null default 1.0 check (speaking_rate between 0.25 and 4.0),
  audio_path text,
  duration_ms integer,
  byte_size integer,
  generation_status public.generation_status not null default 'pending',
  error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, text_hash, voice_name, speaking_rate)
);

create index if not exists audio_files_book_idx on public.audio_files (book_id);
create index if not exists audio_files_page_idx on public.audio_files (page_id);

-- ---------------------------------------------------------------------------
-- bookmarks
-- ---------------------------------------------------------------------------
create table if not exists public.bookmarks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  page_number integer not null check (page_number >= 1),
  paragraph_index integer check (paragraph_index >= 0),
  label text check (char_length(label) <= 200),
  note text check (char_length(note) <= 2000),
  created_at timestamptz not null default now()
);

create index if not exists bookmarks_user_book_idx on public.bookmarks (user_id, book_id, page_number);

-- ---------------------------------------------------------------------------
-- highlights
-- ---------------------------------------------------------------------------
create table if not exists public.highlights (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  page_id uuid not null references public.book_pages (id) on delete cascade,
  paragraph_index integer not null check (paragraph_index >= 0),
  start_offset integer not null check (start_offset >= 0),
  end_offset integer not null,
  selected_text text not null check (char_length(selected_text) <= 5000),
  color text not null default 'yellow' check (color in ('yellow', 'green', 'blue', 'pink')),
  note text check (char_length(note) <= 2000),
  created_at timestamptz not null default now(),
  check (end_offset > start_offset)
);

create index if not exists highlights_user_book_idx on public.highlights (user_id, book_id, page_id);

-- ---------------------------------------------------------------------------
-- reading_progress
-- ---------------------------------------------------------------------------
create table if not exists public.reading_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  current_page integer not null default 1 check (current_page >= 1),
  current_paragraph integer not null default 0 check (current_paragraph >= 0),
  playback_position real not null default 0 check (playback_position >= 0),
  percent_complete real not null default 0 check (percent_complete between 0 and 100),
  updated_at timestamptz not null default now(),
  unique (user_id, book_id)
);

create index if not exists reading_progress_user_idx on public.reading_progress (user_id, updated_at desc);

-- ---------------------------------------------------------------------------
-- user_settings
-- ---------------------------------------------------------------------------
create table if not exists public.user_settings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  theme text not null default 'system' check (theme in ('light', 'dark', 'system')),
  reader_theme text not null default 'paper' check (reader_theme in ('paper', 'sepia', 'night')),
  font_size integer not null default 18 check (font_size between 12 and 36),
  line_height real not null default 1.8 check (line_height between 1.2 and 2.6),
  font_family text not null default 'sans' check (font_family in ('sans', 'serif')),
  bengali_voice text not null default 'bn-IN-Wavenet-A',
  english_voice text not null default 'en-US-Neural2-F',
  speaking_rate real not null default 1.0 check (speaking_rate between 0.5 and 2.0),
  volume real not null default 1.0 check (volume between 0 and 1),
  auto_advance boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- processing_jobs
-- ---------------------------------------------------------------------------
create table if not exists public.processing_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  book_id uuid not null references public.books (id) on delete cascade,
  page_id uuid references public.book_pages (id) on delete cascade,
  job_type public.job_type not null,
  status public.job_status not null default 'queued',
  attempts integer not null default 0 check (attempts >= 0),
  max_attempts integer not null default 3 check (max_attempts between 1 and 10),
  last_error text,
  locked_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists processing_jobs_queue_idx on public.processing_jobs (book_id, status, created_at);
create unique index if not exists processing_jobs_one_active_per_page
  on public.processing_jobs (page_id, job_type)
  where status in ('queued', 'running');

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['profiles','books','book_pages','extracted_text','audio_files','user_settings','processing_jobs','reading_progress']
  loop
    execute format('drop trigger if exists %I_set_updated_at on public.%I', t, t);
    execute format('create trigger %I_set_updated_at before update on public.%I for each row execute function public.set_updated_at()', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- New user bootstrap: profile + default settings
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'full_name', ''), 120))
  on conflict (id) do nothing;

  insert into public.user_settings (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Ownership helper used by child-table policies
-- ---------------------------------------------------------------------------
create or replace function public.owns_book(p_book_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.books b
    where b.id = p_book_id and b.user_id = (select auth.uid())
  );
$$;

revoke all on function public.owns_book(uuid) from public;
grant execute on function public.owns_book(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.books enable row level security;
alter table public.book_pages enable row level security;
alter table public.extracted_text enable row level security;
alter table public.audio_files enable row level security;
alter table public.bookmarks enable row level security;
alter table public.highlights enable row level security;
alter table public.reading_progress enable row level security;
alter table public.user_settings enable row level security;
alter table public.processing_jobs enable row level security;

-- profiles
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles for select to authenticated
  using (id = (select auth.uid()));
drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- books
drop policy if exists "books_all_own" on public.books;
create policy "books_all_own" on public.books for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- book_pages (through the parent book)
drop policy if exists "book_pages_all_own" on public.book_pages;
create policy "book_pages_all_own" on public.book_pages for all to authenticated
  using (public.owns_book(book_id)) with check (public.owns_book(book_id));

-- extracted_text
drop policy if exists "extracted_text_all_own" on public.extracted_text;
create policy "extracted_text_all_own" on public.extracted_text for all to authenticated
  using (public.owns_book(book_id)) with check (public.owns_book(book_id));

-- audio_files: readable by owner; written only by the server (service role)
drop policy if exists "audio_files_select_own" on public.audio_files;
create policy "audio_files_select_own" on public.audio_files for select to authenticated
  using (user_id = (select auth.uid()));

-- bookmarks
drop policy if exists "bookmarks_all_own" on public.bookmarks;
create policy "bookmarks_all_own" on public.bookmarks for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and public.owns_book(book_id));

-- highlights
drop policy if exists "highlights_all_own" on public.highlights;
create policy "highlights_all_own" on public.highlights for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and public.owns_book(book_id));

-- reading_progress
drop policy if exists "reading_progress_all_own" on public.reading_progress;
create policy "reading_progress_all_own" on public.reading_progress for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and public.owns_book(book_id));

-- user_settings
drop policy if exists "user_settings_select_own" on public.user_settings;
create policy "user_settings_select_own" on public.user_settings for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "user_settings_insert_own" on public.user_settings;
create policy "user_settings_insert_own" on public.user_settings for insert to authenticated
  with check (user_id = (select auth.uid()));
drop policy if exists "user_settings_update_own" on public.user_settings;
create policy "user_settings_update_own" on public.user_settings for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- processing_jobs: owner can read status; server manages rows
drop policy if exists "processing_jobs_select_own" on public.processing_jobs;
create policy "processing_jobs_select_own" on public.processing_jobs for select to authenticated
  using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Storage buckets (all private)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('book-files',  'book-files',  false, 104857600, array['application/pdf']),
  ('page-images', 'page-images', false, 20971520,  array['image/jpeg', 'image/png', 'image/webp']),
  ('book-covers', 'book-covers', false, 5242880,   array['image/jpeg', 'image/png', 'image/webp']),
  ('audio',       'audio',       false, 10485760,  array['audio/mpeg'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Objects must live under "<user_id>/..." in each bucket.
drop policy if exists "bookvoice_read_own_objects" on storage.objects;
create policy "bookvoice_read_own_objects" on storage.objects for select to authenticated
  using (
    bucket_id in ('book-files', 'page-images', 'book-covers', 'audio')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "bookvoice_insert_own_objects" on storage.objects;
create policy "bookvoice_insert_own_objects" on storage.objects for insert to authenticated
  with check (
    bucket_id in ('book-files', 'page-images', 'book-covers')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "bookvoice_update_own_objects" on storage.objects;
create policy "bookvoice_update_own_objects" on storage.objects for update to authenticated
  using (
    bucket_id in ('book-files', 'page-images', 'book-covers')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "bookvoice_delete_own_objects" on storage.objects;
create policy "bookvoice_delete_own_objects" on storage.objects for delete to authenticated
  using (
    bucket_id in ('book-files', 'page-images', 'book-covers', 'audio')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
