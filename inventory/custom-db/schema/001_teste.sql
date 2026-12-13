-- Tabela de teste, só para o banco ter algo. O schema de verdade será desenhado no passo 1.9.
CREATE TABLE teste_hosts (
  id        INT UNSIGNED  NOT NULL AUTO_INCREMENT PRIMARY KEY,
  hostname  VARCHAR(63)   NOT NULL UNIQUE,  -- 63: limite de um rótulo DNS
  criado_em TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO teste_hosts (hostname) VALUES ('app01'), ('db01');
