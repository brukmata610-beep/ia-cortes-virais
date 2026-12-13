-- IA Cortes Virais - suporte a upload (etapa 3B)
-- Adiciona colunas de upload e funcoes usadas somente pelo servidor.

alter table public.projects
  add column source_filename text,
  add column source_upload_id text;

-- Cria o projeto do upload, respeitando o limite de projetos ativos.
-- Retorna 0 linhas quando o limite foi atingido.
create or replace function public.create_upload_project(
  p_id uuid,
  p_user uuid,
  p_title text,
  p_filename text,
  p_size bigint,
  p_key text,
  p_max_active integer default 2
)
returns setof public.projects
language plpgsql
set search_path = ''
as $$
declare
  v_active integer;
  v_project public.projects;
begin
  -- Serializa criacoes simultaneas do mesmo usuario
  perform 1 from public.profiles where id = p_user for update;

  select count(*) into v_active
  from public.projects
  where user_id = p_user
    and status in ('uploading', 'queued', 'transcribing', 'analyzing', 'rendering');

  if v_active >= p_max_active then
    return;
  end if;

  insert into public.projects (
    id, user_id, title, status, source_key, source_filename, source_size_bytes
  )
  values (p_id, p_user, p_title, 'uploading', p_key, p_filename, p_size)
  returning * into v_project;

  return next v_project;
end;
$$;

-- Busca um projeto do usuario (retorna 0 linhas se nao for dele)
create or replace function public.get_upload_project(p_project uuid, p_user uuid)
returns setof public.projects
language sql
stable
set search_path = ''
as $$
  select * from public.projects where id = p_project and user_id = p_user;
$$;

-- Guarda o identificador do upload em partes
create or replace function public.set_project_upload_id(
  p_project uuid,
  p_user uuid,
  p_upload_id text
)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  update public.projects
  set source_upload_id = p_upload_id
  where id = p_project and user_id = p_user and status = 'uploading';
  return found;
end;
$$;

-- Upload concluido: coloca o projeto na fila de processamento.
-- Retorna: not_found | not_uploading | enqueued
create or replace function public.enqueue_project(p_project uuid, p_user uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  v_status public.project_status;
  v_cancel boolean;
begin
  select status, cancel_requested into v_status, v_cancel
  from public.projects
  where id = p_project and user_id = p_user
  for update;

  if not found then
    return 'not_found';
  end if;

  if v_status <> 'uploading' or v_cancel then
    return 'not_uploading';
  end if;

  update public.projects
  set status = 'queued',
      progress = 0,
      current_stage = 'Na fila',
      source_upload_id = null
  where id = p_project;

  insert into public.jobs (project_id, kind)
  values (p_project, 'process_video');

  return 'enqueued';
end;
$$;

-- Somente o servidor pode chamar estas funcoes
revoke all on function public.create_upload_project(uuid, uuid, text, text, bigint, text, integer) from public, anon, authenticated;
revoke all on function public.get_upload_project(uuid, uuid) from public, anon, authenticated;
revoke all on function public.set_project_upload_id(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.enqueue_project(uuid, uuid) from public, anon, authenticated;

grant execute on function public.create_upload_project(uuid, uuid, text, text, bigint, text, integer) to service_role;
grant execute on function public.get_upload_project(uuid, uuid) to service_role;
grant execute on function public.set_project_upload_id(uuid, uuid, text) to service_role;
grant execute on function public.enqueue_project(uuid, uuid) to service_role;
