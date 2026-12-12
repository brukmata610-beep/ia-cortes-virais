-- IA Cortes Virais - migration inicial (etapa 1)
-- Cria: tipo project_status, tabelas profiles e projects, RLS e realtime.

-- 1) Status possiveis de um projeto
create type public.project_status as enum (
  'uploading',
  'queued',
  'transcribing',
  'analyzing',
  'rendering',
  'done',
  'failed',
  'canceled'
);

-- 2) Funcao generica para manter updated_at atualizado
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- 3) Perfis (1 por usuario do Supabase Auth)
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'Perfil publico de cada usuario autenticado.';

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- 4) Cria o perfil automaticamente quando um usuario se cadastra
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(new.email, '@', 1))
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 5) Projetos (cada live enviada vira um projeto)
create table public.projects (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 200),
  status public.project_status not null default 'uploading',
  progress smallint not null default 0 check (progress between 0 and 100),
  current_stage text,
  error_message text,
  cancel_requested boolean not null default false,
  source_key text,
  source_size_bytes bigint check (source_size_bytes is null or source_size_bytes > 0),
  duration_seconds integer check (duration_seconds is null or duration_seconds >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.projects is 'Projetos de corte. Status e progresso sao alterados somente pelo servidor.';

create index projects_user_created_idx
  on public.projects (user_id, created_at desc);

create index projects_active_status_idx
  on public.projects (status)
  where status in ('queued', 'transcribing', 'analyzing', 'rendering');

create trigger projects_set_updated_at
  before update on public.projects
  for each row execute function public.set_updated_at();

-- 6) Seguranca (RLS): cada usuario so enxerga os proprios dados
alter table public.profiles enable row level security;
alter table public.projects enable row level security;

create policy profiles_select_own
  on public.profiles for select to authenticated
  using ((select auth.uid()) = id);

create policy profiles_update_own
  on public.profiles for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

create policy projects_select_own
  on public.projects for select to authenticated
  using ((select auth.uid()) = user_id);

create policy projects_insert_own
  on public.projects for insert to authenticated
  with check (
    (select auth.uid()) = user_id
    and status = 'uploading'
    and progress = 0
    and cancel_requested = false
  );

-- 7) Permissoes de tabela (camada extra alem do RLS)
revoke all on public.profiles from anon;
revoke all on public.projects from anon;
revoke insert, delete on public.profiles from authenticated;
revoke update, delete on public.projects from authenticated;

-- 8) Atualizacoes em tempo real do status dos projetos no app
alter publication supabase_realtime add table public.projects;
