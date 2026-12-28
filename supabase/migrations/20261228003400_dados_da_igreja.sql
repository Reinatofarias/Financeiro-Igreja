-- Dados da igreja que aparecem nas páginas, nos e-mails e nas mensagens: contato, cor e textos prontos.
-- Quem muda continua sendo o administrador, pela regra que a tabela já tem. O logo usa o bucket "identidade".
alter table public.organizations
  add column phone text check (phone ~ '^\d{10,13}$'),
  add column address text check (length(address) <= 200),
  add column brand_color text check (brand_color ~ '^#[0-9a-f]{6}$'),
  add column messages jsonb not null default '{}'::jsonb check (jsonb_typeof(messages) = 'object' and length(messages::text) <= 20000);
