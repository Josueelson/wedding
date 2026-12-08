-- =====================================================================
--  Invitation de mariage — schéma Supabase
--  À exécuter UNE fois dans : Supabase > SQL Editor > New query > Run
--  Rejouable sans danger (create if not exists / create or replace).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. TABLES
-- ---------------------------------------------------------------------

-- Un événement = un mariage. Il appartient au compte des mariés (owner_id).
create table if not exists public.events (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null references auth.users(id) on delete cascade,

  groom_name         text not null default 'Elvis Lushima',
  bride_name         text not null default 'Celia Petemoya',

  -- Mariage civil
  civil_date         date,
  civil_time         text,
  civil_place        text,
  -- Bénédiction nuptiale (cérémonie principale : sa date est affichée en tête)
  religious_date     date,
  religious_time     text,
  religious_place    text,
  -- Réception
  reception_date     date default '2026-12-18',
  reception_time     text default '18h',
  reception_place    text default 'Salle BARAKA',
  reception_address  text default 'Avenue Mpolo vs Kinkondja',

  map_url            text default 'https://www.google.com/maps/search/?api=1&query=Salle+BARAKA+Avenue+Mpolo+Kinkondja',          -- lien Google Maps complet (facultatif)
  rsvp_deadline      date default '2026-12-15',          -- date limite de réponse
  welcome_text       text,          -- phrase d'accueil
  info_text          text,          -- tenue, informations pratiques…
  closing_text       text,          -- mot de fin
  share_message      text,          -- modèle du message WhatsApp ({nom}, {lien}, {mariés})
  max_drinks         int  not null default 2 check (max_drinks between 0 and 10),

  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

-- Un seul événement par compte (le back-office gère "votre" mariage).
create unique index if not exists events_owner_unique on public.events(owner_id);

-- Catalogue des boissons proposées aux invités.
create table if not exists public.drinks (
  id        bigint generated always as identity primary key,
  event_id  uuid not null references public.events(id) on delete cascade,
  name      text not null,
  kind      text not null default 'soft' check (kind in ('alcohol', 'soft')),
  sort      int  not null default 0,
  active    boolean not null default true
);
create index if not exists drinks_event_idx on public.drinks(event_id);

-- Une invitation = un invité (ou un couple / une famille) + sa réponse.
create table if not exists public.invitations (
  id                  uuid primary key default gen_random_uuid(),
  event_id            uuid not null references public.events(id) on delete cascade,

  -- Jeton secret du lien personnel : /?i=<token>
  token               text not null unique
                      default substr(replace(gen_random_uuid()::text, '-', ''), 1, 12),

  -- Qui est invité
  title               text,                  -- Mr, Mme, Famille…
  full_name           text not null,
  phone               text,
  email               text,
  category            text,                  -- Famille, Amis, Collègues…
  side                text check (side in ('groom', 'bride', 'both')),

  -- Placement
  table_name          text,
  seats               int not null default 1 check (seats between 1 and 50),

  -- À quelles cérémonies il est convié
  invited_civil       boolean not null default true,
  invited_religious   boolean not null default true,
  invited_reception   boolean not null default true,

  personal_message    text,                  -- mot personnel affiché sur SON invitation
  notes               text,                  -- notes privées (jamais visibles de l'invité)

  -- Réponse de l'invité
  status              text not null default 'pending'
                      check (status in ('pending', 'confirmed', 'declined')),
  people_count        int  not null default 0 check (people_count >= 0),
  drink_ids           bigint[] not null default '{}',
  message             text,                  -- livre d'or
  message_at          timestamptz,
  responded_at        timestamptz,

  -- Suivi
  shared_at           timestamptz,           -- quand le lien a été partagé
  first_opened_at     timestamptz,
  last_opened_at      timestamptz,
  open_count          int not null default 0,

  created_at          timestamptz not null default now()
);
create index if not exists invitations_event_idx on public.invitations(event_id);

-- ---------------------------------------------------------------------
-- 2. TRIGGERS
-- ---------------------------------------------------------------------

create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

drop trigger if exists events_touch on public.events;
create trigger events_touch before update on public.events
  for each row execute function public.touch_updated_at();

-- À la création d'un événement : boissons par défaut.
create or replace function public.seed_default_drinks() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.drinks (event_id, name, kind, sort) values
    (new.id, 'Simba',     'alcohol',  10),
    (new.id, 'Castel',    'alcohol',  20),
    (new.id, '33 Export', 'alcohol',  30),
    (new.id, 'Dopel',     'alcohol',  40),
    (new.id, 'Chui',      'alcohol',  50),
    (new.id, 'Beaufort',  'alcohol',  60),
    (new.id, 'Fanta',     'soft',     70),
    (new.id, 'Coca',      'soft',     80),
    (new.id, 'Sprite',    'soft',     90),
    (new.id, 'L''eau',    'soft',    100);
  return new;
end $$;

drop trigger if exists events_seed_drinks on public.events;
create trigger events_seed_drinks after insert on public.events
  for each row execute function public.seed_default_drinks();

-- Invités côté mari (88 invitations réparties sur 18 tables).
create or replace function public.seed_groom_invitations(p_event_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.invitations (
    event_id, title, full_name, phone, side, table_name, seats,
    invited_civil, invited_religious, invited_reception
  )
  select
    p_event_id, v.title, v.full_name, v.phone, 'groom', v.table_name, v.seats,
    false, false, true
  from (values
    -- TABLE : PARIS
    ('Mm',     'JOELLE ET MARINI',        '0998731595', 'PARIS',     2),
    ('Couple', 'MALOBA',                  '0974045472', 'PARIS',     2),
    ('Couple', 'KAWEL',                   '0900087805', 'PARIS',     2),
    ('Couple', 'TENKESHA',                '0995837373', 'PARIS',     2),
    ('Mm',     'LISETTE ET JOJO',         '0822718501', 'PARIS',     2),
    -- TABLE : ROME
    ('Mr',     'RUSHCA ET ANTOINE',       '0976691792', 'ROME',      2),
    ('Mr',     'JOHN ET JONATHAN',        '0846878017', 'ROME',      2),
    ('Mr',     'KEVIN ET CHARLES DAVID',  '0977091016', 'ROME',      2),
    ('Mr',     'ALAIN ET NATHAN',         '0975504262', 'ROME',      2),
    ('Mr',     'JOSH ET CHADRACK',        '0973162221', 'ROME',      2),
    -- TABLE : ATHENES
    ('Couple', 'KUMWIMBA',                '0992685266', 'ATHENES',   2),
    ('Couple', 'CLAUDE KASONGO',          '0844042378', 'ATHENES',   2),
    ('Couple', 'PAUL MBUYI',              '0995603140', 'ATHENES',   2),
    ('Couple', 'MICHEL MUSUNGAYI',        '0819394745', 'ATHENES',   2),
    ('Mr',     'ERNESTE ET JONATHAN',     '0973863940', 'ATHENES',   2),
    -- TABLE : TOKYO
    ('Couple', 'JOSUE MWAMBA',            '0970700507', 'TOKYO',     2),
    ('Mm',     'ADIDJA ET NOELLA',        '0811921451', 'TOKYO',     2),
    ('Mr',     'SELEMANI ET JONATHAN',    '0970084188', 'TOKYO',     2),
    ('Couple', 'ALEX SHABANI',            '0994192190', 'TOKYO',     2),
    ('Couple', 'OLIVIER NGOYI',           '0974661241', 'TOKYO',     2),
    -- TABLE : ANKARA
    ('Couple', 'MUBULAYI',                '0854442712', 'ANKARA',    2),
    ('Couple', 'KYAKU',                   '0998323511', 'ANKARA',    2),
    ('Couple', 'KASHALA',                 '0997108999', 'ANKARA',    2),
    ('Couple', 'MPONGO',                  '0907159998', 'ANKARA',    2),
    ('Couple', 'HERI',                    '0995253085', 'ANKARA',    2),
    -- TABLE : LISBONNE
    ('Couple', 'BRIALY KIBWE',            '0990611338', 'LISBONNE',  2),
    ('Couple', 'OLAME MANDE',             '0992072828', 'LISBONNE',  2),
    ('Couple', 'MONGA',                   '0852053742', 'LISBONNE',  2),
    ('Couple', 'ABDOULE KOT',             '0997695448', 'LISBONNE',  2),
    ('Couple', 'MUTATSHI',                '0970485226', 'LISBONNE',  2),
    -- TABLE : MADRID
    ('Couple', 'NYALOSASSO',              '0977007153', 'MADRID',    2),
    ('Couple', 'NSONSA',                  '0990514144', 'MADRID',    2),
    ('Couple', 'DEDE',                    '0994753663', 'MADRID',    2),
    ('Couple', 'KANANGA',                 '0822245627', 'MADRID',    2),
    ('Couple', 'ASSANI',                  '0971158677', 'MADRID',    2),
    -- TABLE : BERNE
    ('Couple', 'JONNY',                   '0892244448', 'BERNE',     2),
    ('Couple', 'OSCAR KASHIBA',           '0973510555', 'BERNE',     2),
    ('Couple', 'MARCELLE KANDI',          '0893708313', 'BERNE',     2),
    ('Couple', 'MARIE TUNDA',             '0815624070', 'BERNE',     2),
    ('Mr',     'ISAAC ET ELIE',           '0973686859', 'BERNE',     2),
    -- TABLE : JAKARTA
    ('Couple', 'NAGNAU KANANGILA',        '0893374618', 'JAKARTA',   2),
    ('Couple', 'ROMEO',                   '0998871796', 'JAKARTA',   2),
    ('Couple', 'MUYA',                    '0972308635', 'JAKARTA',   2),
    ('Couple', 'ARIS MWEHU',              '0979510588', 'JAKARTA',   2),
    ('Couple', 'MUTWAKADILA',             '0816035576', 'JAKARTA',   2),
    -- TABLE : DODOMA
    ('Mm',     'MAISHA ET APPOLINE',      '0994901539', 'DODOMA',    2),
    ('Couple', 'JOYS ALIMASI',            '0852402064', 'DODOMA',    2),
    ('Couple', 'POY',                     '0992566746', 'DODOMA',    2),
    ('Couple', 'ALBERT',                  '0995830674', 'DODOMA',    2),
    ('Mm',     'OSSA ET MAMBA',           '0971545837', 'DODOMA',    2),
    -- TABLE : OTTAWA
    ('Mm',     'HORTENSE ET SARAH',       '0976309784', 'OTTAWA',    2),
    ('Couple', 'JACQUES MWAMBA',          '0978585839', 'OTTAWA',    2),
    ('Mm',     'MWANVUA ET NAOMIE',       '0975410527', 'OTTAWA',    2),
    ('Couple', 'WALKAT',                  '0893715551', 'OTTAWA',    2),
    ('Couple', 'EMMANUEL',                '0815308836', 'OTTAWA',    2),
    -- TABLE : KIGALI
    ('Couple', 'ZUZE',                    '0828522074', 'KIGALI',    2),
    ('Couple', 'SERAPHIN',                '0836933140', 'KIGALI',    2),
    ('Mr',     'DERICK ET YIPHTA',        '0971021414', 'KIGALI',    2),
    ('Mm',     'LYDIA ET CLHOE',          '0987751225', 'KIGALI',    2),
    ('Mr',     'REAGAN ET DORCAS',        '0971126738', 'KIGALI',    2),
    -- TABLE : NEW DEHLI
    ('Mr',     'PRINCE ET JOYS LOMANGE',  '0976865550', 'NEW DEHLI', 2),
    ('Couple', 'FISTON',                  '0990173436', 'NEW DEHLI', 2),
    ('Couple', 'JEANVIL',                 '0993059219', 'NEW DEHLI', 2),
    ('Mr',     'ELIKAKIM ET FLORENCE',    '0831711165', 'NEW DEHLI', 2),
    ('Mr',     'YELU ET JOYS',            '0852427681', 'NEW DEHLI', 2),
    -- TABLE : NEW YORK
    ('Mm',     'VICTORINE ET MICAL',      '0990618967', 'NEW YORK',  2),
    ('Mm',     'MIRIAME ET ESTHER',       '0833745843', 'NEW YORK',  2),
    ('Couple', 'KAZADI',                  '0817164253', 'NEW YORK',  2),
    ('Mr',     'PROVIDENCE ET DAMARIS',   '0992990231', 'NEW YORK',  2),
    ('Mr',     'WENDY ET RAHEM',          '0980460918', 'NEW YORK',  2),
    -- TABLE : RIYAD
    ('Couple', 'DANI KABEYA',             '0977423392', 'RIYAD',     2),
    ('Couple', 'BEDELE',                  '0995932222', 'RIYAD',     2),
    ('Couple', 'CHRIS MULUMBA',           '0856242810', 'RIYAD',     2),
    ('Couple', 'JEHU KAMBALE',            '0977004295', 'RIYAD',     2),
    ('Couple', 'JOHN KABALE',             '0814045700', 'RIYAD',     2),
    -- TABLE : PEKIN
    ('Couple', 'ASSANI KAYO',             '0997012212', 'PEKIN',     2),
    ('Couple', 'LAMBERT',                 '0826500018', 'PEKIN',     2),
    ('Couple', 'EMMANUEL YUMA',           '0993621111', 'PEKIN',     2),
    ('Couple', 'BULUNGU',                 '0897447317', 'PEKIN',     2),
    ('Mr',     'CHARLY ET BOCKEUR',       '0894863333', 'PEKIN',     2),
    -- TABLE : SEOUL
    ('Couple', 'RUFFIN',                  '0853114049', 'SEOUL',     2),
    ('Couple', 'JONAS ELUMBA',            '0983218913', 'SEOUL',     2),
    ('Couple', 'FISTON KAYEMBE',          '0994134892', 'SEOUL',     2),
    ('Couple', 'OKITO MBEYA',             '0813292632', 'SEOUL',     2),
    ('Mr',     'EMONGO ET MA MAMBA',      null,         'SEOUL',     2),
    -- TABLE : ABOU DABI
    ('Mr',     'PIANZOL MBUYA',           '0971944675', 'ABOU DABI', 1),
    ('Couple', 'ENOCH',                   '0991588907', 'ABOU DABI', 2),
    ('Couple', 'BILLY KISIMBA',           '0991062805', 'ABOU DABI', 2)
  ) as v(title, full_name, phone, table_name, seats)
  where not exists (
    select 1 from public.invitations i
     where i.event_id = p_event_id
       and upper(coalesce(i.title, '')) = upper(coalesce(v.title, ''))
       and upper(i.full_name) = upper(v.full_name)
       and upper(coalesce(i.table_name, '')) = upper(v.table_name)
  );
end $$;

-- Comparaison sans accents, espaces, ponctuation ni majuscules
create or replace function public.k(t text) returns text language sql immutable as $f$
  select regexp_replace(translate(upper(coalesce(t,'')),
    'ÀÂÄÇÉÈÊËÎÏÔÖÙÛÜàâäçéèêëîïôöùûü','AAACEEEEIIOOUUUAAACEEEEIIOOUUU'),
    '[^A-Z0-9]','','g') $f$;
create or replace function public.tel(t text) returns text language sql immutable as $f$
  select nullif(right(regexp_replace(coalesce(t,''),'[^0-9]','','g'),9),'') $f$;

-- Invités côté mariée (75 invitations / 127 personnes).
-- N'ajoute que les absents et n'utilise que des tables libres.
create or replace function public.seed_bride_invitations(p_event_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  g text; cible text; besoin int;
  tables text[] := array['AFGHANISTAN','CHINE','GÉORGIE','BRUNEI','ARMÉNIE','BHOUTAN','ÉMIRATS ARABES','PÉROU','CHILI','ARGENTINE','BOLIVIE','COLOMBIE','ÉQUATEUR','JAMAÏQUE','CUBA','GUATEMALA','SALVADOR','PANAMA','COSTA RICA'];
begin
  drop table if exists src, manquants;
  create temp table src(title text, full_name text, phone text, category text,
                        table_name text, seats int);
  insert into src values
    -- Groupe 1 — TABLE : AFGHANISTAN (10 pers.)
    ('Couple', 'BIBISH',                   '+243976253818', 'Sarah',         'AFGHANISTAN',    2),
    ('Couple', 'CEDRICK',                  '+243971858289', 'Sarah',         'AFGHANISTAN',    2),
    ('Couple', 'JAMES',                    '+243994842900', 'Sarah',         'AFGHANISTAN',    2),
    ('Couple', 'CLEMENTINE MALILO',        '+243975669860', 'Sarah',         'AFGHANISTAN',    2),
    ('Couple', 'MARIE KILOLO',             '+243978886273', 'Sarah',         'AFGHANISTAN',    2),
    -- Groupe 2 — TABLE : CHINE (10 pers.)
    ('Couple', 'NICOLE LUTAMBI',           '+243975709037', 'Sarah',         'CHINE',          2),
    ('Couple', 'RICHARD',                  '+243995599900', 'Sarah',         'CHINE',          2),
    (null,     'JULES',                    '+243894387555', 'Sarah',         'CHINE',          1),
    (null,     'MA EUGÉNIE ET EUGENIE',    '+243810762319', 'Sarah',         'CHINE',          1),
    ('Couple', 'CORNEILLE',                '+243998336252', 'Jean-Baptiste', 'CHINE',          2),
    (null,     'JEANCY MULOPWE',           '+243990070007', 'Jean-Baptiste', 'CHINE',          1),
    (null,     'PÈRE ALPHONSE',            '+243973958888', 'Jean-Baptiste', 'CHINE',          1),
    -- Groupe 3 — TABLE : GÉORGIE (10 pers.)
    ('Couple', 'JEAN PAUL BIRURU',         '+243851488616', 'Maman',         'GÉORGIE',        2),
    (null,     'MAMAN NONO (MAMAN DE DIDI)', null,          'Maman',         'GÉORGIE',        1),
    (null,     'OLIVE BURUKU',             '+243994312900', 'Maman',         'GÉORGIE',        1),
    ('Couple', 'CECILE (et chauffeur)',    null,            'Maman',         'GÉORGIE',        2),
    ('Couple', 'COSTENCE',                 '+243977539115', 'Maman',         'GÉORGIE',        2),
    (null,     'DA EVE ET GODE',           '+243995345868', 'Maman',         'GÉORGIE',        1),
    (null,     'DA SILVIE',                '+243993527631', 'Maman',         'GÉORGIE',        1),
    -- Groupe 4 — TABLE : BRUNEI (10 pers.)
    (null,     'DA GISÈLE',                null,            'Maman Rachel',  'BRUNEI',         1),
    (null,     'JEAN-MARIE',               '+243976700938', 'Maman Rachel',  'BRUNEI',         1),
    ('Couple', 'TOUSSAINT ET EUNICE',      '+243996675715', 'Maman Rachel',  'BRUNEI',         2),
    (null,     'DA GÉGÉ ET JACQUIE',       null,            'Maman JOJO',    'BRUNEI',         1),
    ('Couple', 'MPULUMBA',                 '+243990089564', 'Maman JOJO',    'BRUNEI',         2),
    (null,     'DA JULIE',                 null,            'Mamkubwa',      'BRUNEI',         1),
    (null,     'STEPHIE BENDERA',          null,            'Mamkubwa',      'BRUNEI',         1),
    (null,     'DA SOLANGE',               null,            'Maman',         'BRUNEI',         1),
    -- Groupe 5 — TABLE : ARMÉNIE (10 pers.)
    ('Couple', 'JONATHAN MATULU',          '+243976285558', 'Famille 2',     'ARMÉNIE',        2),
    ('Couple', 'PATRICIA BEYA',            '+243999770463', 'Famille 2',     'ARMÉNIE',        2),
    (null,     'FLORI',                    '+243992972053', 'Famille 2',     'ARMÉNIE',        1),
    ('Couple', 'EUNICE',                   '+243998113722', 'Famille 2',     'ARMÉNIE',        2),
    ('Couple', 'MBAYO',                    '+243995802144', 'Jean-Baptiste', 'ARMÉNIE',        2),
    (null,     'LOLA YOLANDE',             '+243976153405', null,            'ARMÉNIE',        1),
    -- Groupe 6 — TABLE : BHOUTAN (10 pers.)
    ('Couple', 'ANGEL ET CHANCEL',         '+243970805679', 'Amie',          'BHOUTAN',        2),
    ('Couple', 'ANNA',                     '+243971431336', 'Amie',          'BHOUTAN',        2),
    ('Couple', 'MARLEINE ET MARLÈNE',      '+243858250057', 'Amie',          'BHOUTAN',        2),
    ('Couple', 'SOSTENE WILONDJA',         '+243820930690', 'Ami',           'BHOUTAN',        2),
    ('Couple', 'RACHEL MULEKA',            '+243898155759', 'Maman JOJO',    'BHOUTAN',        2),
    -- Groupe 7 — TABLE : ÉMIRATS ARABES (10 pers.)
    ('Couple', 'CELINE',                   '+243811924649', 'Voisine',       'ÉMIRATS ARABES', 2),
    ('Couple', 'HELEINE',                  '+243974947486', 'Voisine',       'ÉMIRATS ARABES', 2),
    ('Couple', 'MIREILLE',                 '+243995155853', 'Voisins',       'ÉMIRATS ARABES', 2),
    ('Couple', 'CHIZA',                    null,            'Gaël',          'ÉMIRATS ARABES', 2),
    ('Couple', 'NOVIC',                    null,            'Gaël',          'ÉMIRATS ARABES', 2),
    -- Groupe 8 — TABLE : PÉROU (10 pers.)
    ('Couple', 'MYRA',                     '+243978121387', 'Ancien',        'PÉROU',          2),
    ('Couple', 'NATHAN',                   '+243997217100', 'Ancien',        'PÉROU',          2),
    (null,     'JEAN SUTA',                '+243812868873', 'Ancien',        'PÉROU',          1),
    ('Couple', 'LAURE PETEMOYA',           '+243822949361', 'Serge',         'PÉROU',          2),
    ('Couple', 'GAUTIER',                  '+243993050097', 'Chimelle',      'PÉROU',          2),
    (null,     'PAPA PETEMOYA',            null,            null,            'PÉROU',          1),
    -- Groupe 9 — TABLE : CHILI (10 pers.)
    ('Couple', 'JAMILLA',                  '+243994097022', 'Da Yvette',     'CHILI',          2),
    ('Couple', 'BAPTISTE PTEMOYA',         '+243991155772', null,            'CHILI',          2),
    ('Couple', 'DADY KALMERY',             '+243854802441', null,            'CHILI',          2),
    ('Couple', 'DIDIER KALMERY',           '+243990147399', null,            'CHILI',          2),
    ('Couple', 'DOUDOU',                   null,            null,            'CHILI',          2),
    -- Groupe 10 — TABLE : ARGENTINE (10 pers.)
    ('Couple', 'FEFE',                     null,            null,            'ARGENTINE',      2),
    ('Couple', 'GAEL PETEMOYA',            '+243970072930', null,            'ARGENTINE',      2),
    ('Couple', 'JANVIER',                  null,            null,            'ARGENTINE',      2),
    ('Couple', 'JEAN PETEMOYA',            '+243903269951', null,            'ARGENTINE',      2),
    ('Couple', 'JOYCE ET CHRISTIAN KASONGO', '+243995407741', null,          'ARGENTINE',      2),
    -- Groupe 11 — TABLE : BOLIVIE (10 pers.)
    ('Couple', 'JOYEUX MUCHIZA',           null,            null,            'BOLIVIE',        2),
    ('Couple', 'SERRA',                    null,            null,            'BOLIVIE',        2),
    ('Couple', 'STÉPHANE',                 null,            null,            'BOLIVIE',        2),
    ('Couple', 'TACK (TABITA)',            null,            null,            'BOLIVIE',        2),
    ('Couple', 'YVETTE',                   '+243991038738', null,            'BOLIVIE',        2),
    -- Groupe 12 — TABLE : COLOMBIE (10 pers.)
    ('Couple', 'SIMON',                    '+243998801550', null,            'COLOMBIE',       2),
    ('Couple', 'MA TOUSSAINT ET SINISA',   '+243971038061', null,            'COLOMBIE',       2),
    ('Couple', 'TOUSSAINT',                '+243998113722', null,            'COLOMBIE',       2),
    ('Couple', 'PATRICK NYEMBO',           '+243995269898', null,            'COLOMBIE',       2),
    (null,     'CHRISTIAN BIRURU',         '+243997038923', null,            'COLOMBIE',       1),
    (null,     'DA ROSELLE',               null,            null,            'COLOMBIE',       1),
    -- Groupe 13 — TABLE : ÉQUATEUR (7 pers.)
    ('Couple', 'RICHARD',                  '+243970289034', null,            'ÉQUATEUR',       2),
    ('Couple', 'RUBENE KALOMBO MUKENG',    '+243975635554', null,            'ÉQUATEUR',       2),
    (null,     'DA ROSETTE',               '+243813523111', null,            'ÉQUATEUR',       1),
    (null,     'PLACIDE',                  '+243977539115', null,            'ÉQUATEUR',       1),
    (null,     'DA LAURE*',                '+243997785931', null,            'ÉQUATEUR',       1);

    -- Doublon = même nom ET même numéro (ou numéro absent d'un côté)
    create temp table manquants on commit drop as
      select s.* from src s where not exists (
        select 1 from public.invitations i
         where i.event_id = p_event_id
           and public.k(i.full_name) = public.k(s.full_name)
           and (public.tel(i.phone) = public.tel(s.phone)
                or ((public.tel(i.phone) is null or public.tel(s.phone) is null)
                    and i.side is distinct from 'groom')));

    foreach g in array tables[1:13] loop
      select sum(seats) into besoin from manquants where table_name = g;
      continue when besoin is null;
      -- Table prévue, sinon une table de réserve, sinon une autre table libre.
      -- Libre = vide, ou occupée seulement par des invités de ce même groupe.
      select c.t into cible
        from unnest(array[g] || tables[14:19] || tables[1:13]) with ordinality c(t, n)
       where not exists (
               select 1 from public.invitations i
                where i.event_id = p_event_id and public.k(i.table_name) = public.k(c.t)
                  and not exists (select 1 from src s where s.table_name = g
                                   and public.k(s.full_name) = public.k(i.full_name)))
         and besoin + (select coalesce(sum(i.seats),0) from public.invitations i
                        where i.event_id = p_event_id and public.k(i.table_name) = public.k(c.t)) <= 10
       order by c.n limit 1;
      -- Aucune table libre : l'invité est ajouté sans table (à placer au back-office)

      -- Reprendre l'orthographe déjà utilisée en base pour cette table
      cible := coalesce((select i.table_name from public.invitations i
         where i.event_id = p_event_id and public.k(i.table_name) = public.k(cible) limit 1), cible);

      insert into public.invitations (event_id, title, full_name, phone, category,
        side, table_name, seats, invited_civil, invited_religious, invited_reception)
      select p_event_id, title, full_name, phone, category, 'bride', cible, seats, false, false, true
        from manquants where table_name = g;
      raise notice 'Groupe % : % place(s) ajoutée(s), table %', g, besoin, coalesce(cible, 'à définir');
    end loop;

  drop table if exists src, manquants;
end $$;

create or replace function public.seed_default_invitations() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.seed_groom_invitations(new.id);
  perform public.seed_bride_invitations(new.id);
  return new;
end $$;

drop trigger if exists events_seed_invitations on public.events;
create trigger events_seed_invitations after insert on public.events
  for each row execute function public.seed_default_invitations();

-- ---------------------------------------------------------------------
-- 3. SÉCURITÉ (RLS) : seuls les mariés lisent/écrivent les tables
--    Les invités (anonymes) passent EXCLUSIVEMENT par les 2 fonctions
--    ci-dessous, avec leur jeton secret.
-- ---------------------------------------------------------------------

alter table public.events      enable row level security;
alter table public.drinks      enable row level security;
alter table public.invitations enable row level security;

revoke all on public.events, public.drinks, public.invitations from anon;

drop policy if exists events_owner on public.events;
create policy events_owner on public.events
  for all to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid());

drop policy if exists drinks_owner on public.drinks;
create policy drinks_owner on public.drinks
  for all to authenticated
  using (exists (select 1 from public.events e where e.id = event_id and e.owner_id = auth.uid()))
  with check (exists (select 1 from public.events e where e.id = event_id and e.owner_id = auth.uid()));

drop policy if exists invitations_owner on public.invitations;
create policy invitations_owner on public.invitations
  for all to authenticated
  using (exists (select 1 from public.events e where e.id = event_id and e.owner_id = auth.uid()))
  with check (exists (select 1 from public.events e where e.id = event_id and e.owner_id = auth.uid()));

-- ---------------------------------------------------------------------
-- 4. FONCTIONS PUBLIQUES (appelées par la page d'invitation)
-- ---------------------------------------------------------------------

-- Retourne l'invitation, l'événement et les boissons — sans aucune donnée privée.
create or replace function public.get_invitation(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  inv public.invitations;
  ev  public.events;
begin
  select * into inv from public.invitations where token = p_token;
  if not found then
    return null;
  end if;
  select * into ev from public.events where id = inv.event_id;

  update public.invitations
     set open_count      = open_count + 1,
         last_opened_at  = now(),
         first_opened_at = coalesce(first_opened_at, now())
   where id = inv.id;

  return jsonb_build_object(
    'invitation', jsonb_build_object(
      'title', inv.title, 'full_name', inv.full_name,
      'table_name', inv.table_name, 'seats', inv.seats,
      'invited_civil', inv.invited_civil,
      'invited_religious', inv.invited_religious,
      'invited_reception', inv.invited_reception,
      'personal_message', inv.personal_message,
      'status', inv.status, 'people_count', inv.people_count,
      'drink_ids', to_jsonb(inv.drink_ids),
      'message', inv.message, 'responded_at', inv.responded_at
    ),
    'event', jsonb_build_object(
      'groom_name', ev.groom_name, 'bride_name', ev.bride_name,
      'civil_date', ev.civil_date, 'civil_time', ev.civil_time, 'civil_place', ev.civil_place,
      'religious_date', ev.religious_date, 'religious_time', ev.religious_time, 'religious_place', ev.religious_place,
      'reception_date', ev.reception_date, 'reception_time', ev.reception_time,
      'reception_place', ev.reception_place, 'reception_address', ev.reception_address,
      'map_url', ev.map_url, 'rsvp_deadline', ev.rsvp_deadline,
      'welcome_text', ev.welcome_text, 'info_text', ev.info_text, 'closing_text', ev.closing_text,
      'max_drinks', ev.max_drinks
    ),
    'drinks', (
      select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name, 'kind', d.kind)
                                order by d.sort, d.id), '[]'::jsonb)
        from public.drinks d
       where d.event_id = ev.id and d.active
    )
  );
end $$;

-- Enregistre (ou modifie) la réponse d'un invité. Toutes les valeurs sont revalidées côté serveur.
create or replace function public.submit_rsvp(
  p_token   text,
  p_status  text,
  p_people  int,
  p_drinks  bigint[],
  p_message text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  inv      public.invitations;
  ev       public.events;
  v_people int;
  v_drinks bigint[];
  v_msg    text;
begin
  select * into inv from public.invitations where token = p_token;
  if not found then
    raise exception 'invitation_not_found' using errcode = 'P0001';
  end if;
  select * into ev from public.events where id = inv.event_id;

  if p_status not in ('confirmed', 'declined') then
    raise exception 'invalid_status' using errcode = 'P0001';
  end if;

  if p_status = 'confirmed' then
    v_people := least(greatest(coalesce(p_people, 1), 1), inv.seats);
    select coalesce(array_agg(d.id order by d.sort, d.id), '{}') into v_drinks
      from public.drinks d
     where d.id = any(coalesce(p_drinks, '{}')) and d.event_id = inv.event_id and d.active;
    if cardinality(v_drinks) > ev.max_drinks then
      raise exception 'too_many_drinks' using errcode = 'P0001';
    end if;
  else
    v_people := 0;
    v_drinks := '{}';
  end if;

  v_msg := nullif(left(btrim(coalesce(p_message, '')), 1000), '');

  update public.invitations set
    status       = p_status,
    people_count = v_people,
    drink_ids    = v_drinks,
    message_at   = case when v_msg is null then null
                        when v_msg is distinct from message then now()
                        else message_at end,
    message      = v_msg,
    responded_at = now()
  where id = inv.id;

  return jsonb_build_object(
    'status', p_status, 'people_count', v_people,
    'drink_ids', to_jsonb(v_drinks), 'message', v_msg, 'responded_at', now()
  );
end $$;

revoke all on function public.seed_groom_invitations(uuid)                   from public, anon, authenticated;
revoke all on function public.seed_bride_invitations(uuid)                   from public, anon, authenticated;
revoke all on function public.get_invitation(text)                              from public;
revoke all on function public.submit_rsvp(text, text, int, bigint[], text)      from public;
grant execute on function public.get_invitation(text)                           to anon, authenticated;
grant execute on function public.submit_rsvp(text, text, int, bigint[], text)   to anon, authenticated;

-- Événement existant : compléter les invités manquants.
do $$
declare
  v_event_id uuid;
begin
  for v_event_id in select id from public.events loop
    if not exists (
      select 1 from public.invitations i where i.event_id = v_event_id and i.side = 'groom'
    ) then
      perform public.seed_groom_invitations(v_event_id);
    end if;
    perform public.seed_bride_invitations(v_event_id);
  end loop;
end $$;