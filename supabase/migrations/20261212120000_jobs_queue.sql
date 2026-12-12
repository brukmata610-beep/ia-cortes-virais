-- IA Cortes Virais - fila de tarefas (etapa 2B)
-- Cria a tabela jobs e as funcoes da fila: pegar tarefa, heartbeat,
-- finalizar, recuperar tarefas travadas e cancelar projeto.
-- Somente o servidor (service_role) pode usar estas funcoes.

create type public.job_status as enum (
  'queued',
  'running',
  'succeeded',
  'failed',
  'canceled'
);

create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  kind text not null check (kind in ('process_video')),
  status public.job_status not null default 'queued',
  attempts smallint not null default 0,
  max_attempts smallint not null default 3,
  locked_by text,
  locked_at timestamptz,
  heartbeat_at timestamptz,
  run_after timestamptz not null default now(),
  error_message text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.jobs is 'Fila de tarefas de processamento. Acesso somente pelo servidor.';

-- Uma unica tarefa ativa (na fila ou rodando) por projeto
create unique index jobs_one_active_per_project
  on public.jobs (project_id)
  where status in ('queued', 'running');

create index jobs_claim_idx
  on public.jobs (run_after, created_at)
  where status = 'queued';

create index jobs_running_heartbeat_idx
  on public.jobs (heartbeat_at)
  where status = 'running';

create trigger jobs_set_updated_at
  before update on public.jobs
  for each row execute function public.set_updated_at();

-- Seguranca: RLS ligado e nenhuma policy = ninguem do app acessa
alter table public.jobs enable row level security;
revoke all on public.jobs from anon, authenticated;

-- Pega a proxima tarefa da fila (nunca entrega a mesma tarefa a dois workers)
create or replace function public.claim_next_job(p_worker text)
returns setof public.jobs
language plpgsql
set search_path = ''
as $$
begin
  return query
  with next_job as (
    select id
    from public.jobs
    where status = 'queued' and run_after <= now()
    order by created_at
    for update skip locked
    limit 1
  ),
  claimed as (
    update public.jobs j
    set status = 'running',
        attempts = j.attempts + 1,
        locked_by = p_worker,
        locked_at = now(),
        heartbeat_at = now(),
        error_message = null
    from next_job
    where j.id = next_job.id
    returning j.*
  )
  select * from claimed;
end;
$$;

-- "Estou vivo": true se este worker ainda e o dono da tarefa
create or replace function public.job_heartbeat(p_job uuid, p_worker text)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  update public.jobs
  set heartbeat_at = now()
  where id = p_job and status = 'running' and locked_by = p_worker;
  return found;
end;
$$;

-- Finaliza a tarefa: succeeded, failed ou canceled
create or replace function public.finish_job(
  p_job uuid,
  p_worker text,
  p_status public.job_status,
  p_error text default null
)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  if p_status not in ('succeeded', 'failed', 'canceled') then
    raise exception 'Status final invalido: %', p_status;
  end if;

  update public.jobs
  set status = p_status,
      error_message = p_error,
      locked_by = null,
      locked_at = null
  where id = p_job and status = 'running' and locked_by = p_worker;
  return found;
end;
$$;

-- Recupera tarefas de workers que pararam de responder.
-- Volta para a fila ate max_attempts; depois marca tarefa e projeto como failed.
create or replace function public.recover_stale_jobs(
  p_stale_after interval default interval '2 minutes'
)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v_count integer;
begin
  with stale as (
    update public.jobs
    set status = case
          when attempts < max_attempts then 'queued'::public.job_status
          else 'failed'::public.job_status
        end,
        locked_by = null,
        locked_at = null,
        error_message = case
          when attempts < max_attempts
            then 'Worker parou de responder; tarefa recolocada na fila.'
          else 'Worker parou de responder; limite de tentativas atingido.'
        end
    where status = 'running'
      and heartbeat_at < now() - p_stale_after
    returning project_id, status
  ),
  failed_projects as (
    update public.projects p
    set status = 'failed',
        error_message = 'O processamento falhou apos varias tentativas.'
    from stale s
    where p.id = s.project_id and s.status = 'failed'
    returning p.id
  )
  select count(*) into v_count from stale;

  return v_count;
end;
$$;

-- Cancela um projeto do usuario.
-- Retorna: not_found | already_finished | canceled | cancel_requested
create or replace function public.request_project_cancel(p_project uuid, p_user uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  v_status public.project_status;
begin
  select status into v_status
  from public.projects
  where id = p_project and user_id = p_user
  for update;

  if not found then
    return 'not_found';
  end if;

  if v_status in ('done', 'failed', 'canceled') then
    return 'already_finished';
  end if;

  update public.projects set cancel_requested = true where id = p_project;

  -- Tarefas que ainda estao na fila sao canceladas na hora
  update public.jobs
  set status = 'canceled'
  where project_id = p_project and status = 'queued';

  -- Se ha um worker rodando, ele cancela na proxima checagem
  if exists (
    select 1 from public.jobs
    where project_id = p_project and status = 'running'
  ) then
    return 'cancel_requested';
  end if;

  update public.projects
  set status = 'canceled', current_stage = null
  where id = p_project;
  return 'canceled';
end;
$$;

-- Somente o servidor pode chamar as funcoes
revoke all on function public.claim_next_job(text) from public, anon, authenticated;
revoke all on function public.job_heartbeat(uuid, text) from public, anon, authenticated;
revoke all on function public.finish_job(uuid, text, public.job_status, text) from public, anon, authenticated;
revoke all on function public.recover_stale_jobs(interval) from public, anon, authenticated;
revoke all on function public.request_project_cancel(uuid, uuid) from public, anon, authenticated;

grant execute on function public.claim_next_job(text) to service_role;
grant execute on function public.job_heartbeat(uuid, text) to service_role;
grant execute on function public.finish_job(uuid, text, public.job_status, text) to service_role;
grant execute on function public.recover_stale_jobs(interval) to service_role;
grant execute on function public.request_project_cancel(uuid, uuid) to service_role;
