-- Testa a fila: pegar tarefa, heartbeat, recuperacao, cancelamento e permissoes.
-- Qualquer falha interrompe o script com a mensagem "FALHA: ...".

\set ON_ERROR_STOP on

insert into auth.users (id, email)
values ('00000000-0000-0000-0000-0000000000c3', 'c@example.com');

-- ===== Pegar tarefa =====
insert into public.projects (id, user_id, title, status)
values ('00000000-0000-0000-0000-0000000000d1',
        '00000000-0000-0000-0000-0000000000c3', 'Projeto D', 'queued');

insert into public.jobs (project_id, kind)
values ('00000000-0000-0000-0000-0000000000d1', 'process_video');

do $$
declare
  j public.jobs;
begin
  select * into j from public.claim_next_job('worker-1');
  if j.id is null or j.status <> 'running' or j.attempts <> 1 or j.locked_by <> 'worker-1' then
    raise exception 'FALHA: claim_next_job nao entregou a tarefa corretamente';
  end if;

  select * into j from public.claim_next_job('worker-2');
  if j.id is not null then
    raise exception 'FALHA: a mesma tarefa foi entregue a dois workers';
  end if;
end
$$;

-- ===== Heartbeat =====
do $$
declare
  v_job uuid;
begin
  select id into v_job from public.jobs
  where project_id = '00000000-0000-0000-0000-0000000000d1';

  if not public.job_heartbeat(v_job, 'worker-1') then
    raise exception 'FALHA: o dono da tarefa nao conseguiu enviar heartbeat';
  end if;
  if public.job_heartbeat(v_job, 'worker-2') then
    raise exception 'FALHA: outro worker enviou heartbeat da tarefa';
  end if;
end
$$;

-- ===== Recuperacao: 1a vez volta para a fila =====
update public.jobs
set heartbeat_at = now() - interval '10 minutes'
where project_id = '00000000-0000-0000-0000-0000000000d1';

do $$
declare
  n integer;
  j public.jobs;
begin
  n := public.recover_stale_jobs(interval '2 minutes');
  if n <> 1 then
    raise exception 'FALHA: deveria recuperar 1 tarefa, recuperou %', n;
  end if;

  select * into j from public.jobs
  where project_id = '00000000-0000-0000-0000-0000000000d1';
  if j.status <> 'queued' or j.locked_by is not null or j.attempts <> 1 then
    raise exception 'FALHA: tarefa nao voltou para a fila corretamente';
  end if;
end
$$;

-- ===== Recuperacao: 2a tentativa volta para a fila =====
do $$
declare
  j public.jobs;
begin
  select * into j from public.claim_next_job('worker-1');
  if j.attempts <> 2 then
    raise exception 'FALHA: contador de tentativas deveria ser 2';
  end if;
end
$$;

update public.jobs
set heartbeat_at = now() - interval '10 minutes'
where project_id = '00000000-0000-0000-0000-0000000000d1';

select public.recover_stale_jobs(interval '2 minutes');

-- ===== Recuperacao: 3a tentativa esgota e falha o projeto =====
do $$
declare
  j public.jobs;
  v_project_status public.project_status;
begin
  select * into j from public.claim_next_job('worker-1');
  if j.attempts <> 3 then
    raise exception 'FALHA: contador de tentativas deveria ser 3';
  end if;
end
$$;

update public.jobs
set heartbeat_at = now() - interval '10 minutes'
where project_id = '00000000-0000-0000-0000-0000000000d1';

do $$
declare
  j public.jobs;
  v_project_status public.project_status;
begin
  perform public.recover_stale_jobs(interval '2 minutes');

  select * into j from public.jobs
  where project_id = '00000000-0000-0000-0000-0000000000d1';
  if j.status <> 'failed' then
    raise exception 'FALHA: tarefa deveria ter falhado apos 3 tentativas';
  end if;

  select status into v_project_status from public.projects
  where id = '00000000-0000-0000-0000-0000000000d1';
  if v_project_status <> 'failed' then
    raise exception 'FALHA: projeto deveria estar failed';
  end if;
end
$$;

-- ===== Cancelar tarefa que ainda esta na fila =====
insert into public.projects (id, user_id, title, status)
values ('00000000-0000-0000-0000-0000000000e4',
        '00000000-0000-0000-0000-0000000000c3', 'Projeto E', 'queued');

insert into public.jobs (project_id, kind)
values ('00000000-0000-0000-0000-0000000000e4', 'process_video');

do $$
declare
  v_result text;
  v_project_status public.project_status;
  v_job_status public.job_status;
begin
  v_result := public.request_project_cancel(
    '00000000-0000-0000-0000-0000000000e4',
    '00000000-0000-0000-0000-0000000000b2'
  );
  if v_result <> 'not_found' then
    raise exception 'FALHA: outro usuario conseguiu cancelar o projeto';
  end if;

  v_result := public.request_project_cancel(
    '00000000-0000-0000-0000-0000000000e4',
    '00000000-0000-0000-0000-0000000000c3'
  );
  if v_result <> 'canceled' then
    raise exception 'FALHA: cancelamento imediato deveria retornar canceled, retornou %', v_result;
  end if;

  select status into v_project_status from public.projects
  where id = '00000000-0000-0000-0000-0000000000e4';
  select status into v_job_status from public.jobs
  where project_id = '00000000-0000-0000-0000-0000000000e4';
  if v_project_status <> 'canceled' or v_job_status <> 'canceled' then
    raise exception 'FALHA: projeto e tarefa deveriam estar canceled';
  end if;

  v_result := public.request_project_cancel(
    '00000000-0000-0000-0000-0000000000e4',
    '00000000-0000-0000-0000-0000000000c3'
  );
  if v_result <> 'already_finished' then
    raise exception 'FALHA: cancelar de novo deveria retornar already_finished';
  end if;
end
$$;

-- ===== Cancelar tarefa que ja esta rodando =====
insert into public.projects (id, user_id, title, status)
values ('00000000-0000-0000-0000-0000000000f5',
        '00000000-0000-0000-0000-0000000000c3', 'Projeto F', 'queued');

insert into public.jobs (project_id, kind)
values ('00000000-0000-0000-0000-0000000000f5', 'process_video');

do $$
declare
  j public.jobs;
  v_result text;
  v_cancel boolean;
  v_project_status public.project_status;
begin
  select * into j from public.claim_next_job('w-f5');
  if j.project_id <> '00000000-0000-0000-0000-0000000000f5' then
    raise exception 'FALHA: deveria ter pegado a tarefa do projeto F';
  end if;

  v_result := public.request_project_cancel(
    '00000000-0000-0000-0000-0000000000f5',
    '00000000-0000-0000-0000-0000000000c3'
  );
  if v_result <> 'cancel_requested' then
    raise exception 'FALHA: deveria retornar cancel_requested, retornou %', v_result;
  end if;

  select cancel_requested, status into v_cancel, v_project_status
  from public.projects where id = '00000000-0000-0000-0000-0000000000f5';
  if not v_cancel or v_project_status <> 'queued' then
    raise exception 'FALHA: projeto deveria ter cancel_requested=true e manter o status';
  end if;

  if public.finish_job(j.id, 'outro-worker', 'canceled') then
    raise exception 'FALHA: outro worker finalizou a tarefa';
  end if;
  if not public.finish_job(j.id, 'w-f5', 'canceled') then
    raise exception 'FALHA: o dono nao conseguiu finalizar a tarefa';
  end if;
end
$$;

-- ===== Permissoes =====
set role authenticated;

do $$
begin
  begin
    perform public.claim_next_job('intruso');
    raise exception 'FALHA: usuario logado executou claim_next_job';
  exception
    when insufficient_privilege then
      null;
  end;

  begin
    perform count(*) from public.jobs;
    raise exception 'FALHA: usuario logado leu a tabela jobs';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

reset role;
set role service_role;

do $$
begin
  perform public.recover_stale_jobs(interval '2 minutes');
end
$$;

reset role;
select 'FILA OK' as resultado;
