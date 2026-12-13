-- IA Cortes Virais - permissoes explicitas de tabela
-- Projetos novos do Supabase nao concedem acesso automatico as tabelas
-- do schema public. Aqui damos somente o acesso necessario.

-- App (usuario logado): le os proprios projetos e perfil.
-- Quem decide quais linhas aparecem continua sendo o RLS.
grant select on public.projects to authenticated;
grant select on public.profiles to authenticated;
grant update (display_name) on public.profiles to authenticated;

-- Servidor (service_role): acesso total as tabelas que as funcoes usam.
grant all on public.profiles to service_role;
grant all on public.projects to service_role;
grant all on public.jobs to service_role;
