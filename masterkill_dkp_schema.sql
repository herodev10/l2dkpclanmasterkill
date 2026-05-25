-- ═══════════════════════════════════════════════════════════════
-- CLAN MASTERKILL — DKP SYSTEM — SUPABASE SQL SCHEMA COMPLETO
-- Cole todo este arquivo no Supabase SQL Editor e execute.
-- Database → SQL Editor → New Query → Cole → Run (F5)
-- ═══════════════════════════════════════════════════════════════

-- ───────────────────────────────────────────────────────────────
-- 0. LIMPEZA (opcional — apaga tudo e recria)
--    Descomente apenas se quiser resetar o banco do zero.
-- ───────────────────────────────────────────────────────────────
-- DROP TABLE IF EXISTS dkp_history       CASCADE;
-- DROP TABLE IF EXISTS auction_history   CASCADE;
-- DROP TABLE IF EXISTS bids              CASCADE;
-- DROP TABLE IF EXISTS auctions          CASCADE;
-- DROP TABLE IF EXISTS boss_responses    CASCADE;
-- DROP TABLE IF EXISTS bosses            CASCADE;
-- DROP TABLE IF EXISTS items             CASCADE;
-- DROP TABLE IF EXISTS members           CASCADE;
-- DROP TABLE IF EXISTS players           CASCADE;
-- DROP TABLE IF EXISTS cps               CASCADE;
-- DROP TABLE IF EXISTS clans             CASCADE;


-- ═══════════════════════════════════════════════════════════════
-- 1. TABELAS PRINCIPAIS
-- ═══════════════════════════════════════════════════════════════

-- Clans do jogo
CREATE TABLE IF NOT EXISTS clans (
  name TEXT PRIMARY KEY
);

-- Combat Parties (sub-grupos do clan)
CREATE TABLE IF NOT EXISTS cps (
  name TEXT PRIMARY KEY,
  clan TEXT REFERENCES clans(name) ON DELETE SET NULL
);

-- Jogadores / Personagens
CREATE TABLE IF NOT EXISTS players (
  id         BIGINT       PRIMARY KEY,
  name       TEXT         NOT NULL,
  cls        TEXT         NOT NULL DEFAULT 'DPS',
  dkp        INTEGER      NOT NULL DEFAULT 0,
  spent      INTEGER      NOT NULL DEFAULT 0,
  raids      INTEGER      NOT NULL DEFAULT 0,
  cp         TEXT         REFERENCES cps(name) ON DELETE SET NULL,
  created_at TIMESTAMPTZ  DEFAULT now()
);

-- Contas de login dos membros
CREATE TABLE IF NOT EXISTS members (
  id          BIGINT       PRIMARY KEY,
  user_name   TEXT         UNIQUE NOT NULL,
  pass_hash   TEXT         NOT NULL,
  char_name   TEXT         NOT NULL,
  player_id   BIGINT       REFERENCES players(id) ON DELETE SET NULL,
  status      TEXT         NOT NULL DEFAULT 'pending',   -- pending | approved | rejected
  clan        TEXT         REFERENCES clans(name) ON DELETE SET NULL,
  role        TEXT         NOT NULL DEFAULT 'member',    -- member | moderator
  mod_cp      TEXT         REFERENCES cps(name) ON DELETE SET NULL,
  discord     TEXT         DEFAULT '',
  cls         TEXT         DEFAULT 'DPS',
  created_at  TIMESTAMPTZ  DEFAULT now(),
  approved_at TIMESTAMPTZ
);

-- Itens do catálogo (drops de boss)
CREATE TABLE IF NOT EXISTS items (
  id         BIGINT      PRIMARY KEY,
  name       TEXT        NOT NULL,
  type       TEXT        NOT NULL DEFAULT 'Joia',        -- Arma | Armadura | Joia | Talismã | Acessório
  boss       TEXT        NOT NULL DEFAULT '',
  rarity     TEXT        NOT NULL DEFAULT 'rare',        -- legendary | epic | rare
  grade      TEXT        DEFAULT '',                     -- S | A | B | C | ''
  cost       INTEGER     NOT NULL DEFAULT 100,
  icon       TEXT        DEFAULT '💎',
  in_auction BOOLEAN     DEFAULT false,
  created_at TIMESTAMPTZ DEFAULT now()
);

-- Agenda de bosses
CREATE TABLE IF NOT EXISTS bosses (
  id         BIGINT      PRIMARY KEY,
  name       TEXT        NOT NULL,
  type       TEXT        NOT NULL DEFAULT 'raid',        -- raid | epic
  icon       TEXT        DEFAULT '☠',
  boss_date  DATE,
  boss_time  TIME,
  dkp        INTEGER     DEFAULT 0,
  note       TEXT        DEFAULT '',
  code       TEXT        DEFAULT '',
  created_at TIMESTAMPTZ DEFAULT now()
);

-- Confirmações de presença em bosses
CREATE TABLE IF NOT EXISTS boss_responses (
  boss_id      BIGINT      NOT NULL REFERENCES bosses(id)  ON DELETE CASCADE,
  player_id    BIGINT      NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  player_name  TEXT        NOT NULL DEFAULT '',
  photo_url    TEXT,
  confirmed    BOOLEAN     DEFAULT false,
  confirmed_at TIMESTAMPTZ,
  created_at   TIMESTAMPTZ DEFAULT now(),
  PRIMARY KEY (boss_id, player_id)
);


-- ═══════════════════════════════════════════════════════════════
-- 2. TABELAS DE LEILÃO
-- ═══════════════════════════════════════════════════════════════

-- Leilões ativos
CREATE TABLE IF NOT EXISTS auctions (
  id         BIGINT      PRIMARY KEY,
  item_id    BIGINT      NOT NULL REFERENCES items(id) ON DELETE RESTRICT,
  min_bid    INTEGER     DEFAULT 50,
  ends_at    TIMESTAMPTZ NOT NULL,
  closed     BOOLEAN     DEFAULT false,
  winner_id  BIGINT      REFERENCES players(id) ON DELETE SET NULL,   -- ← NOVO: quem ganhou
  winner_name TEXT       DEFAULT '',                                   -- ← NOVO: cache do nome
  final_bid  INTEGER     DEFAULT 0,                                   -- ← NOVO: valor final
  created_at TIMESTAMPTZ DEFAULT now()
);

-- Lances dos jogadores (múltiplos lances permitidos — qualquer membro pode dar lance)
-- id é BIGSERIAL para evitar colisões entre clientes diferentes
-- A restrição UNIQUE foi removida para permitir lances ilimitados de qualquer jogador.
-- O upsert da aplicação usa ON CONFLICT (auction_id, player_id) para atualizar o lance
-- existente de um jogador, mas qualquer número de jogadores distintos pode dar lance.
CREATE TABLE IF NOT EXISTS bids (
  id         BIGSERIAL   PRIMARY KEY,
  auction_id BIGINT      NOT NULL REFERENCES auctions(id) ON DELETE CASCADE,
  player_id  BIGINT      NOT NULL REFERENCES players(id)  ON DELETE CASCADE,
  value      INTEGER     NOT NULL,
  created_at TIMESTAMPTZ DEFAULT now()
);

-- Índice único para suportar upsert ON CONFLICT (auction_id, player_id)
-- Permite que cada jogador atualize seu próprio lance, sem limitar quem pode dar lance
CREATE UNIQUE INDEX IF NOT EXISTS uq_bid_player_auction ON bids (auction_id, player_id);

-- Histórico permanente de leilões encerrados
CREATE TABLE IF NOT EXISTS auction_history (
  id          BIGSERIAL   PRIMARY KEY,
  auction_id  BIGINT,                                                  -- referência original (pode ser nulo se apagado)
  item_id     BIGINT      REFERENCES items(id) ON DELETE SET NULL,     -- ← NOVO
  item_name   TEXT        NOT NULL,
  item_type   TEXT        DEFAULT '',                                   -- ← NOVO
  item_grade  TEXT        DEFAULT '',
  item_boss   TEXT        DEFAULT '',
  item_rarity TEXT        DEFAULT '',                                   -- ← NOVO
  winner_id   BIGINT      REFERENCES players(id) ON DELETE SET NULL,   -- ← NOVO: FK para player
  winner      TEXT        NOT NULL,                                     -- cache do nome
  dkp         INTEGER     NOT NULL,
  closed_at   TIMESTAMPTZ DEFAULT now(),
  created_at  TIMESTAMPTZ DEFAULT now()
);


-- ═══════════════════════════════════════════════════════════════
-- 3. HISTÓRICO DE DKP
-- ═══════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS dkp_history (
  id         BIGSERIAL   PRIMARY KEY,
  type       TEXT        NOT NULL DEFAULT 'earn',    -- earn | spend
  player_id  BIGINT      REFERENCES players(id) ON DELETE SET NULL,
  text       TEXT        DEFAULT '',
  points     INTEGER     DEFAULT 0,
  by_who     TEXT        DEFAULT 'Sistema',
  created_at TIMESTAMPTZ DEFAULT now()
);


-- ═══════════════════════════════════════════════════════════════
-- 4. ÍNDICES (performance)
-- ═══════════════════════════════════════════════════════════════

CREATE INDEX IF NOT EXISTS idx_players_dkp          ON players(dkp DESC);
CREATE INDEX IF NOT EXISTS idx_players_cp           ON players(cp);
CREATE INDEX IF NOT EXISTS idx_members_user         ON members(user_name);
CREATE INDEX IF NOT EXISTS idx_members_player       ON members(player_id);
CREATE INDEX IF NOT EXISTS idx_members_status       ON members(status);
CREATE INDEX IF NOT EXISTS idx_items_in_auction     ON items(in_auction);
CREATE INDEX IF NOT EXISTS idx_bosses_date          ON bosses(boss_date, boss_time);
CREATE INDEX IF NOT EXISTS idx_boss_responses_boss  ON boss_responses(boss_id);
CREATE INDEX IF NOT EXISTS idx_boss_responses_player ON boss_responses(player_id);
CREATE INDEX IF NOT EXISTS idx_auctions_closed      ON auctions(closed);
CREATE INDEX IF NOT EXISTS idx_auctions_item        ON auctions(item_id);
CREATE INDEX IF NOT EXISTS idx_auctions_ends_at     ON auctions(ends_at);
CREATE INDEX IF NOT EXISTS idx_bids_auction         ON bids(auction_id);
CREATE INDEX IF NOT EXISTS idx_bids_player          ON bids(player_id);
CREATE INDEX IF NOT EXISTS idx_bids_value           ON bids(auction_id, value DESC);
CREATE INDEX IF NOT EXISTS idx_auction_history_winner ON auction_history(winner_id);
CREATE INDEX IF NOT EXISTS idx_auction_history_closed ON auction_history(closed_at DESC);
CREATE INDEX IF NOT EXISTS idx_dkp_history_player   ON dkp_history(player_id);
CREATE INDEX IF NOT EXISTS idx_dkp_history_type     ON dkp_history(type);
CREATE INDEX IF NOT EXISTS idx_dkp_history_created  ON dkp_history(created_at DESC);


-- ═══════════════════════════════════════════════════════════════
-- 5. HABILITAR REALTIME (necessário para lances em tempo real)
-- ═══════════════════════════════════════════════════════════════

-- Adiciona tabelas à publicação realtime — ignora erro se já existe
DO $$
BEGIN
  BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE bids;            EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE auctions;        EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE players;         EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE items;           EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE auction_history; EXCEPTION WHEN duplicate_object THEN NULL; END;
END $$;

-- ═══════════════════════════════════════════════════════════════
-- 5b. MIGRAÇÃO: se você executou versão antiga, converte bids.id
--     e dkp_history.id para BIGSERIAL (evita colisão entre membros).
--     Também garante que o índice único existe para suporte ao upsert.
-- ═══════════════════════════════════════════════════════════════
DO $$
BEGIN
  -- bids.id → BIGSERIAL
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_name='bids' AND column_name='id'
               AND column_default IS NULL) THEN
    CREATE SEQUENCE IF NOT EXISTS bids_id_seq OWNED BY bids.id;
    PERFORM setval('bids_id_seq', COALESCE((SELECT MAX(id) FROM bids), 1));
    ALTER TABLE bids ALTER COLUMN id SET DEFAULT nextval('bids_id_seq');
  END IF;
  -- dkp_history.id → BIGSERIAL
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_name='dkp_history' AND column_name='id'
               AND column_default IS NULL) THEN
    CREATE SEQUENCE IF NOT EXISTS dkp_history_id_seq OWNED BY dkp_history.id;
    PERFORM setval('dkp_history_id_seq', COALESCE((SELECT MAX(id) FROM dkp_history), 1));
    ALTER TABLE dkp_history ALTER COLUMN id SET DEFAULT nextval('dkp_history_id_seq');
  END IF;
END $$;


-- ═══════════════════════════════════════════════════════════════
-- 6. ROW LEVEL SECURITY (autenticação é feita pela aplicação)
-- ═══════════════════════════════════════════════════════════════

ALTER TABLE clans           ENABLE ROW LEVEL SECURITY;
ALTER TABLE cps             ENABLE ROW LEVEL SECURITY;
ALTER TABLE players         ENABLE ROW LEVEL SECURITY;
ALTER TABLE members         ENABLE ROW LEVEL SECURITY;
ALTER TABLE items           ENABLE ROW LEVEL SECURITY;
ALTER TABLE bosses          ENABLE ROW LEVEL SECURITY;
ALTER TABLE boss_responses  ENABLE ROW LEVEL SECURITY;
ALTER TABLE auctions        ENABLE ROW LEVEL SECURITY;
ALTER TABLE bids            ENABLE ROW LEVEL SECURITY;
ALTER TABLE auction_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE dkp_history     ENABLE ROW LEVEL SECURITY;

-- Políticas abertas — a segurança é gerida pelo código da aplicação
-- DROP + CREATE porque CREATE POLICY não suporta IF NOT EXISTS
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'clans','cps','players','members','items','bosses',
    'boss_responses','auctions','bids','auction_history','dkp_history'
  ] LOOP
    EXECUTE format('DROP POLICY IF EXISTS "allow_all" ON %I', tbl);
    EXECUTE format('CREATE POLICY "allow_all" ON %I FOR ALL USING (true) WITH CHECK (true)', tbl);
  END LOOP;
END $$;


-- ═══════════════════════════════════════════════════════════════
-- 7. FUNÇÃO + TRIGGER: atualiza in_auction automaticamente
-- ═══════════════════════════════════════════════════════════════

-- Quando um leilão é inserido ou encerrado/deletado, marca/desmarca in_auction no item
CREATE OR REPLACE FUNCTION fn_sync_item_in_auction()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    UPDATE items SET in_auction = true WHERE id = NEW.item_id;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    -- Só desmarca se não houver outro leilão aberto para o mesmo item
    UPDATE items SET in_auction = false
    WHERE id = OLD.item_id
      AND NOT EXISTS (
        SELECT 1 FROM auctions
        WHERE item_id = OLD.item_id AND id <> OLD.id AND closed = false
      );
    RETURN OLD;
  ELSIF TG_OP = 'UPDATE' THEN
    -- Quando o leilão é marcado como closed=true
    IF NEW.closed = true AND OLD.closed = false THEN
      UPDATE items SET in_auction = false
      WHERE id = NEW.item_id
        AND NOT EXISTS (
          SELECT 1 FROM auctions
          WHERE item_id = NEW.item_id AND id <> NEW.id AND closed = false
        );
    END IF;
    RETURN NEW;
  END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_item_in_auction ON auctions;
CREATE TRIGGER trg_sync_item_in_auction
  AFTER INSERT OR UPDATE OR DELETE ON auctions
  FOR EACH ROW EXECUTE FUNCTION fn_sync_item_in_auction();


-- ═══════════════════════════════════════════════════════════════
-- 8. FUNÇÃO + TRIGGER: finaliza leilão automaticamente
--    Quando auctions.closed passa para TRUE, grava em auction_history,
--    debita DKP do vencedor e registra em dkp_history.
-- ═══════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION fn_finalize_auction()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  v_winner_id   BIGINT;
  v_winner_name TEXT;
  v_final_bid   INTEGER;
  v_item        RECORD;
BEGIN
  -- Só age quando o campo closed muda de false → true
  IF NOT (NEW.closed = true AND OLD.closed = false) THEN
    RETURN NEW;
  END IF;

  -- Pega o maior lance
  SELECT b.player_id, p.name, b.value
    INTO v_winner_id, v_winner_name, v_final_bid
    FROM bids b
    JOIN players p ON p.id = b.player_id
   WHERE b.auction_id = NEW.id
   ORDER BY b.value DESC
   LIMIT 1;

  -- Sem lances: apenas encerra
  IF v_winner_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Atualiza o leilão com dados do vencedor
  NEW.winner_id   := v_winner_id;
  NEW.winner_name := v_winner_name;
  NEW.final_bid   := v_final_bid;

  -- Busca dados do item
  SELECT * INTO v_item FROM items WHERE id = NEW.item_id;

  -- Insere no histórico de leilões
  INSERT INTO auction_history
    (auction_id, item_id, item_name, item_type, item_grade, item_boss, item_rarity,
     winner_id, winner, dkp, closed_at)
  VALUES
    (NEW.id, NEW.item_id,
     COALESCE(v_item.name,'?'), COALESCE(v_item.type,''),
     COALESCE(v_item.grade,''), COALESCE(v_item.boss,''),
     COALESCE(v_item.rarity,''),
     v_winner_id, v_winner_name, v_final_bid, now());

  -- Debita DKP do vencedor
  UPDATE players
     SET dkp   = GREATEST(0, dkp - v_final_bid),
         spent = spent + v_final_bid
   WHERE id = v_winner_id;

  -- Registra no dkp_history (id é BIGSERIAL, gerado automaticamente)
  INSERT INTO dkp_history (type, player_id, text, points, by_who)
  VALUES (
    'spend',
    v_winner_id,
    'Venceu leilão: ' || COALESCE(v_item.name,'?') ||
      CASE WHEN COALESCE(v_item.grade,'') <> '' THEN ' [' || v_item.grade || ']' ELSE '' END,
    -v_final_bid,
    'Sistema'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_finalize_auction ON auctions;
CREATE TRIGGER trg_finalize_auction
  BEFORE UPDATE ON auctions
  FOR EACH ROW EXECUTE FUNCTION fn_finalize_auction();


-- ═══════════════════════════════════════════════════════════════
-- 9. VIEW: ranking completo (comodidade para consultas)
-- ═══════════════════════════════════════════════════════════════

CREATE OR REPLACE VIEW vw_ranking AS
SELECT
  p.id,
  p.name,
  p.cls,
  p.dkp,
  p.spent,
  p.dkp + p.spent AS total_earned,
  p.raids,
  p.cp,
  ROW_NUMBER() OVER (ORDER BY p.dkp DESC) AS rank
FROM players p
ORDER BY p.dkp DESC;


-- ═══════════════════════════════════════════════════════════════
-- 10. VIEW: leilão ativo com maior lance atual
-- ═══════════════════════════════════════════════════════════════

CREATE OR REPLACE VIEW vw_active_auctions AS
SELECT
  a.id,
  a.item_id,
  i.name        AS item_name,
  i.grade       AS item_grade,
  i.boss        AS item_boss,
  i.rarity      AS item_rarity,
  i.type        AS item_type,
  i.icon        AS item_icon,
  a.min_bid,
  a.ends_at,
  COALESCE(top.value, a.min_bid)   AS current_bid,
  COALESCE(top.player_name, '—')   AS current_leader,
  top.player_id                    AS leader_id,
  COUNT(b.id)                      AS total_bids
FROM auctions a
JOIN items i ON i.id = a.item_id
LEFT JOIN LATERAL (
  SELECT b2.value, b2.player_id, p2.name AS player_name
  FROM bids b2
  JOIN players p2 ON p2.id = b2.player_id
  WHERE b2.auction_id = a.id
  ORDER BY b2.value DESC
  LIMIT 1
) top ON true
LEFT JOIN bids b ON b.auction_id = a.id
WHERE a.closed = false
GROUP BY a.id, i.name, i.grade, i.boss, i.rarity, i.type, i.icon,
         a.min_bid, a.ends_at, top.value, top.player_id, top.player_name;


-- ═══════════════════════════════════════════════════════════════
-- 11. VIEW: histórico de leilões com dados completos
-- ═══════════════════════════════════════════════════════════════

CREATE OR REPLACE VIEW vw_auction_history AS
SELECT
  ah.id,
  ah.item_name,
  ah.item_grade,
  ah.item_boss,
  ah.item_rarity,
  ah.winner,
  ah.winner_id,
  p.cls         AS winner_cls,
  p.cp          AS winner_cp,
  ah.dkp,
  ah.closed_at
FROM auction_history ah
LEFT JOIN players p ON p.id = ah.winner_id
ORDER BY ah.closed_at DESC;


-- ═══════════════════════════════════════════════════════════════
-- FIM DO SCHEMA
-- ═══════════════════════════════════════════════════════════════
