\set ON_ERROR_STOP 1
grant all on all tables in schema public to authenticated;
grant all on storage.objects to authenticated;
insert into auth.users (id, raw_user_meta_data) values
 ('11111111-1111-1111-1111-111111111111', '{"full_name":"Alice"}'),
 ('22222222-2222-2222-2222-222222222222', '{"full_name":"Bob"}');
select 'profiles created: ' || count(*) from public.profiles;
select 'settings created: ' || count(*) from public.user_settings;

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.books (id, user_id, title, source_type) values ('aaaaaaaa-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Alice book', 'pdf');
insert into public.book_pages (book_id, page_number) values ('aaaaaaaa-0000-0000-0000-000000000001', 1);
insert into storage.objects (bucket_id, name) values ('book-files', '11111111-1111-1111-1111-111111111111/a.pdf');
select 'alice sees books: ' || count(*) from public.books;

set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select 'bob sees books: ' || count(*) from public.books;
select 'bob sees pages: ' || count(*) from public.book_pages;
select 'bob sees objects: ' || count(*) from storage.objects;
\set ON_ERROR_STOP 0
insert into public.book_pages (book_id, page_number) values ('aaaaaaaa-0000-0000-0000-000000000001', 2);
insert into public.books (user_id, title, source_type) values ('11111111-1111-1111-1111-111111111111', 'forged', 'pdf');
insert into storage.objects (bucket_id, name) values ('book-files', '11111111-1111-1111-1111-111111111111/evil.pdf');
insert into public.reading_progress (user_id, book_id) values ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-0000-0000-0000-000000000001');
insert into public.audio_files (user_id, book_id, text_hash, voice_name, language) values ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-0000-0000-0000-000000000001', repeat('a',64), 'v', 'en');
