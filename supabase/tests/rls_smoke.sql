-- Testa se o trigger de perfis e as regras de seguranca (RLS) funcionam.
-- Qualquer falha interrompe o script com a mensagem "FALHA: ...".

\set ON_ERROR_STOP on

-- Dois usuarios de teste (o trigger deve criar um perfil para cada um)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'a@example.com'),
  ('00000000-0000-0000-0000-0000000000b2', 'b@example.com');

do $$
begin
  if (select count(*) from public.profiles) <> 2 then
    raise exception 'FALHA: o trigger nao criou os perfis';
  end if;
end
$$;

-- O projeto do A e criado pelo servidor (usuarios nao inserem direto)
insert into public.projects (user_id, title)
values ('00000000-0000-0000-0000-0000000000a1', 'Projeto do A');

-- ===== Usuario A =====
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);

do $$
begin
  if (select count(*) from public.projects) <> 1 then
    raise exception 'FALHA: A deveria ver exatamente 1 projeto';
  end if;
  if (select count(*) from public.profiles) <> 1 then
    raise exception 'FALHA: A deveria ver somente o proprio perfil';
  end if;
end
$$;

-- A nao pode criar projeto em nome de B
do $$
begin
  begin
    insert into public.projects (user_id, title)
    values ('00000000-0000-0000-0000-0000000000b2', 'Invasao');
    raise exception 'FALHA: A criou um projeto em nome de B';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

-- A nao pode criar projeto direto no banco (so o servidor cria)
do $$
begin
  begin
    insert into public.projects (user_id, title, status)
    values ('00000000-0000-0000-0000-0000000000a1', 'Fraude', 'done');
    raise exception 'FALHA: A criou um projeto direto no banco';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

-- A nao pode alterar projetos (status so muda pelo servidor)
do $$
begin
  begin
    update public.projects set status = 'done';
    raise exception 'FALHA: A conseguiu alterar um projeto';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

-- A nao pode criar perfis diretamente
do $$
begin
  begin
    insert into public.profiles (id, display_name)
    values (gen_random_uuid(), 'Falso');
    raise exception 'FALHA: A criou um perfil diretamente';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

-- A pode atualizar o proprio perfil
do $$
declare
  n integer;
begin
  update public.profiles
  set display_name = 'A novo'
  where id = '00000000-0000-0000-0000-0000000000a1';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'FALHA: A deveria atualizar o proprio perfil';
  end if;
end
$$;

-- ===== Usuario B =====
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b2', false);

do $$
declare
  n integer;
begin
  if (select count(*) from public.projects) <> 0 then
    raise exception 'FALHA: B enxergou projetos do A';
  end if;
  if (select count(*) from public.profiles) <> 1 then
    raise exception 'FALHA: B deveria ver somente o proprio perfil';
  end if;

  update public.profiles
  set display_name = 'hack'
  where id = '00000000-0000-0000-0000-0000000000a1';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'FALHA: B alterou o perfil do A';
  end if;
end
$$;

-- ===== Visitante sem login =====
reset role;
set role anon;

do $$
begin
  begin
    perform count(*) from public.projects;
    raise exception 'FALHA: visitante conseguiu ler projects';
  exception
    when insufficient_privilege then
      null;
  end;
end
$$;

reset role;
select 'RLS OK' as resultado;
