-- Testa as funcoes de upload: limite de projetos ativos, dono do projeto,
-- id do upload e entrada na fila. Falhas aparecem como "FALHA: ...".

\set ON_ERROR_STOP on

insert into auth.users (id, email)
values ('00000000-0000-0000-0000-0000000000aa', 'u@example.com');

-- ===== Limite de projetos ativos (2) =====
do $$
declare
  n integer;
begin
  select count(*) into n from public.create_upload_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000aa',
    'Live 1', 'live1.mp4', 1000, 'sources/u/ab/original.mp4', 2);
  if n <> 1 then
    raise exception 'FALHA: o 1o projeto deveria ser criado';
  end if;

  select count(*) into n from public.create_upload_project(
    '00000000-0000-0000-0000-0000000000ac',
    '00000000-0000-0000-0000-0000000000aa',
    'Live 2', 'live2.mp4', 1000, 'sources/u/ac/original.mp4', 2);
  if n <> 1 then
    raise exception 'FALHA: o 2o projeto deveria ser criado';
  end if;

  select count(*) into n from public.create_upload_project(
    '00000000-0000-0000-0000-0000000000ad',
    '00000000-0000-0000-0000-0000000000aa',
    'Live 3', 'live3.mp4', 1000, 'sources/u/ad/original.mp4', 2);
  if n <> 0 then
    raise exception 'FALHA: o 3o projeto deveria ser bloqueado pelo limite';
  end if;
end
$$;

-- ===== Dono do projeto =====
do $$
declare
  n integer;
  v_key text;
begin
  select count(*) into n from public.get_upload_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000b2');
  if n <> 0 then
    raise exception 'FALHA: outro usuario enxergou o projeto';
  end if;

  select source_key into v_key from public.get_upload_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000aa');
  if v_key <> 'sources/u/ab/original.mp4' then
    raise exception 'FALHA: o dono deveria enxergar o projeto com a chave do arquivo';
  end if;
end
$$;

-- ===== Id do upload =====
do $$
begin
  if not public.set_project_upload_id(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000aa', 'upload-123') then
    raise exception 'FALHA: o dono deveria registrar o id do upload';
  end if;

  if public.set_project_upload_id(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000b2', 'invasor') then
    raise exception 'FALHA: outro usuario registrou id de upload';
  end if;
end
$$;

-- ===== Entrada na fila =====
do $$
declare
  v_result text;
  v_status public.project_status;
  v_jobs integer;
  v_upload text;
begin
  v_result := public.enqueue_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000b2');
  if v_result <> 'not_found' then
    raise exception 'FALHA: outro usuario enfileirou o projeto (%)', v_result;
  end if;

  v_result := public.enqueue_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000aa');
  if v_result <> 'enqueued' then
    raise exception 'FALHA: deveria enfileirar, retornou %', v_result;
  end if;

  select status, source_upload_id into v_status, v_upload
  from public.projects where id = '00000000-0000-0000-0000-0000000000ab';
  if v_status <> 'queued' or v_upload is not null then
    raise exception 'FALHA: projeto deveria estar queued e sem id de upload';
  end if;

  select count(*) into v_jobs from public.jobs
  where project_id = '00000000-0000-0000-0000-0000000000ab' and status = 'queued';
  if v_jobs <> 1 then
    raise exception 'FALHA: deveria existir 1 tarefa na fila';
  end if;

  v_result := public.enqueue_project(
    '00000000-0000-0000-0000-0000000000ab',
    '00000000-0000-0000-0000-0000000000aa');
  if v_result <> 'not_uploading' then
    raise exception 'FALHA: enfileirar duas vezes deveria retornar not_uploading';
  end if;
end
$$;

-- ===== Cancelamento durante o upload =====
do $$
declare
  v_result text;
begin
  perform public.request_project_cancel(
    '00000000-0000-0000-0000-0000000000ac',
    '00000000-0000-0000-0000-0000000000aa');

  v_result := public.enqueue_project(
    '00000000-0000-0000-0000-0000000000ac',
    '00000000-0000-0000-0000-0000000000aa');
  if v_result <> 'not_uploading' then
    raise exception 'FALHA: projeto cancelado nao pode entrar na fila (%)', v_result;
  end if;
end
$$;

-- ===== Permissoes =====
set role authenticated;

do $$
begin
  begin
    perform public.enqueue_project(
      '00000000-0000-0000-0000-0000000000ab',
      '00000000-0000-0000-0000-0000000000aa');
    raise exception 'FALHA: usuario logado executou enqueue_project';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

reset role;
select 'UPLOAD OK' as resultado;
