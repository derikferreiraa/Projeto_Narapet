CREATE DATABASE IF NOT EXISTS narapet_diagnostico
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE narapet_diagnostico;

-- Remove tabelas anteriores na ordem correta caso o script seja reexecutado
DROP TABLE IF EXISTS fato_vendas;
DROP TABLE IF EXISTS dim_canal;
DROP TABLE IF EXISTS dim_produto;
DROP TABLE IF EXISTS dim_cliente;

CREATE TABLE dim_canal (
    id_canal INT PRIMARY KEY,
    nome_canal VARCHAR(50) NOT NULL
);

CREATE TABLE dim_produto (
    id_produto INT PRIMARY KEY,
    nome_produto VARCHAR(150) NOT NULL,
    categoria VARCHAR(60) NOT NULL,
    marca VARCHAR(60) NOT NULL,
    especie VARCHAR(40) NOT NULL,
    preco_tabela DECIMAL(10,2) NOT NULL
);

CREATE TABLE dim_cliente (
    id_cliente INT PRIMARY KEY,
    tipo_cliente VARCHAR(40) NOT NULL,
    cidade VARCHAR(80) NOT NULL,
    bairro VARCHAR(80) NOT NULL,
    data_cadastro DATE NOT NULL
);

CREATE TABLE fato_vendas (
    id_venda INT PRIMARY KEY,
    data_venda DATE NOT NULL,
    id_produto INT NOT NULL,
    id_cliente INT NOT NULL,
    id_canal INT NOT NULL,
    quantidade INT NOT NULL,
    desconto_pct DECIMAL(5,2) NOT NULL,
    valor_total DECIMAL(10,2) NOT NULL,
    prazo_entrega_dias INT NOT NULL,
    nota_avaliacao TINYINT NOT NULL,
    CONSTRAINT fk_fato_produto FOREIGN KEY (id_produto) REFERENCES dim_produto(id_produto),
    CONSTRAINT fk_fato_cliente FOREIGN KEY (id_cliente) REFERENCES dim_cliente(id_cliente),
    CONSTRAINT fk_fato_canal FOREIGN KEY (id_canal) REFERENCES dim_canal(id_canal)
);

-- Carga dos dados (se necessário no seu cliente, troque INFILE por LOCAL INFILE)
SET GLOBAL local_infile = 1;

LOAD DATA INFILE 'C:/Users/vcosta.maria/Documents/narapet_dim_canal.csv'
INTO TABLE dim_canal
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA INFILE 'C:/Users/vcosta.maria/Documents/narapet_dim_produto.csv'
INTO TABLE dim_produto
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA INFILE 'C:/Users/vcosta.maria/Documents/narapet_dim_cliente.csv'
INTO TABLE dim_cliente
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA INFILE 'C:/Users/vcosta.maria/Documents/narapet_fato_vendas.csv'
INTO TABLE fato_vendas
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

-- 1A: Ticket médio vs. mediana por Canal
WITH ordenado_canal AS (
    SELECT
        c.nome_canal,
        f.valor_total,
        ROW_NUMBER() OVER (PARTITION BY c.nome_canal ORDER BY f.valor_total, f.id_venda) AS rn,
        COUNT(*) OVER (PARTITION BY c.nome_canal) AS total_linhas
    FROM fato_vendas f
    JOIN dim_canal c ON f.id_canal = c.id_canal
),
mediana_canal AS (
    SELECT
        nome_canal,
        AVG(valor_total) AS mediana_cliente_tipico
    FROM ordenado_canal
    WHERE rn IN (FLOOR((total_linhas + 1) / 2), CEIL((total_linhas + 1) / 2))
    GROUP BY nome_canal
)
SELECT
    c.nome_canal,
    COUNT(*) AS qtd_itens,
    ROUND(SUM(f.valor_total), 2) AS receita_total,
    ROUND(AVG(f.valor_total), 2) AS ticket_medio,
    ROUND(m.mediana_cliente_tipico, 2) AS mediana_cliente_tipico,
    ROUND(AVG(f.valor_total) - m.mediana_cliente_tipico, 2) AS diferenca_media_mediana
FROM fato_vendas f
JOIN dim_canal c ON f.id_canal = c.id_canal
JOIN mediana_canal m ON c.nome_canal = m.nome_canal
GROUP BY c.nome_canal, m.mediana_cliente_tipico
ORDER BY receita_total DESC;

-- 1B: Ticket médio vs. mediana por Categoria
WITH ordenado_categoria AS (
    SELECT
        p.categoria,
        f.valor_total,
        ROW_NUMBER() OVER (PARTITION BY p.categoria ORDER BY f.valor_total, f.id_venda) AS rn,
        COUNT(*) OVER (PARTITION BY p.categoria) AS total_linhas
    FROM fato_vendas f
    JOIN dim_produto p ON f.id_produto = p.id_produto
),
mediana_categoria AS (
    SELECT
        categoria,
        AVG(valor_total) AS mediana_cliente_tipico
    FROM ordenado_categoria
    WHERE rn IN (FLOOR((total_linhas + 1) / 2), CEIL((total_linhas + 1) / 2))
    GROUP BY categoria
)
SELECT
    p.categoria,
    COUNT(*) AS qtd_itens,
    ROUND(SUM(f.valor_total), 2) AS receita_total,
    ROUND(AVG(f.valor_total), 2) AS ticket_medio,
    ROUND(m.mediana_cliente_tipico, 2) AS mediana_cliente_tipico,
    ROUND(AVG(f.valor_total) - m.mediana_cliente_tipico, 2) AS diferenca_media_mediana
FROM fato_vendas f
JOIN dim_produto p ON f.id_produto = p.id_produto
JOIN mediana_categoria m ON p.categoria = m.categoria
GROUP BY p.categoria, m.mediana_cliente_tipico
ORDER BY ticket_medio DESC;

-- 2: Compras atípicas (outliers) filtradas antes da agregação
WITH ordenados AS (
    SELECT
        valor_total,
        PERCENT_RANK() OVER (ORDER BY valor_total) AS pr
    FROM fato_vendas
),
corte AS (
    SELECT
        MAX(CASE WHEN pr <= 0.75 THEN valor_total END) + 1.5 * (
            MAX(CASE WHEN pr <= 0.75 THEN valor_total END) -
            MAX(CASE WHEN pr <= 0.25 THEN valor_total END)
        ) AS limite_superior
    FROM ordenados
)
SELECT
    cl.tipo_cliente,
    p.categoria,
    COUNT(*) AS qtd_compras_atipicas,
    SUM(f.quantidade) AS unidades_vendidas,
    ROUND(SUM(f.valor_total), 2) AS receita_outliers,
    ROUND(AVG(f.valor_total), 2) AS valor_medio_outlier
FROM fato_vendas f
CROSS JOIN corte ct
JOIN dim_cliente cl ON f.id_cliente = cl.id_cliente
JOIN dim_produto p ON f.id_produto = p.id_produto
WHERE f.valor_total > ct.limite_superior
GROUP BY cl.tipo_cliente, p.categoria
ORDER BY receita_outliers DESC;

-- 3: Dispersão de valor, prazos e avaliações por Canal
SELECT
    c.nome_canal,
    COUNT(*) AS total_vendas,
    ROUND(AVG(f.valor_total), 2) AS ticket_medio,
    ROUND(STDDEV_SAMP(f.valor_total), 2) AS desvio_padrao_valor,
    ROUND(STDDEV_SAMP(f.valor_total) / NULLIF(AVG(f.valor_total), 0), 2) AS coef_variacao_valor,
    ROUND(AVG(f.prazo_entrega_dias), 2) AS prazo_medio_dias,
    MAX(f.prazo_entrega_dias) AS prazo_max_dias,
    ROUND(AVG(f.nota_avaliacao), 2) AS nota_media,
    ROUND(100.0 * SUM(CASE WHEN f.nota_avaliacao <= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_notas_ruins_1_2
FROM fato_vendas f
JOIN dim_canal c ON f.id_canal = c.id_canal
GROUP BY c.nome_canal
ORDER BY coef_variacao_valor DESC;

-- 4A: Impacto dos descontos
SELECT
    desconto_pct,
    COUNT(*) AS qtd_vendas,
    ROUND(SUM(valor_total), 2) AS receita_total,
    ROUND(AVG(valor_total), 2) AS ticket_medio,
    ROUND(AVG(quantidade), 2) AS qtd_media_itens,
    ROUND(AVG(nota_avaliacao), 2) AS nota_media
FROM fato_vendas
GROUP BY desconto_pct
ORDER BY desconto_pct;

-- 4B: Faixas de prazo de entrega excluindo 'Loja Física' via WHERE
SELECT
    CASE
        WHEN f.prazo_entrega_dias <= 2 THEN '01. Até 2 dias'
        WHEN f.prazo_entrega_dias <= 5 THEN '02. 3 a 5 dias'
        WHEN f.prazo_entrega_dias <= 10 THEN '03. 6 a 10 dias'
        ELSE '04. Acima de 10 dias'
    END AS faixa_prazo,
    COUNT(*) AS qtd_vendas,
    ROUND(AVG(f.nota_avaliacao), 2) AS nota_media,
    ROUND(100.0 * SUM(CASE WHEN f.nota_avaliacao <= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_notas_ruins_1_2
FROM fato_vendas f
JOIN dim_canal c ON f.id_canal = c.id_canal
WHERE c.nome_canal <> 'Loja Física'
GROUP BY faixa_prazo
ORDER BY faixa_prazo;

-- 5A: Crescimento YoY por Canal
WITH receita_anual_canal AS (
    SELECT
        c.nome_canal,
        YEAR(f.data_venda) AS ano,
        ROUND(SUM(f.valor_total), 2) AS receita_ano
    FROM fato_vendas f
    JOIN dim_canal c ON f.id_canal = c.id_canal
    GROUP BY c.nome_canal, YEAR(f.data_venda)
)
SELECT
    nome_canal,
    ano,
    receita_ano,
    LAG(receita_ano) OVER (PARTITION BY nome_canal ORDER BY ano) AS receita_ano_anterior,
    ROUND(
        100.0 * (receita_ano - LAG(receita_ano) OVER (PARTITION BY nome_canal ORDER BY ano))
        / NULLIF(LAG(receita_ano) OVER (PARTITION BY nome_canal ORDER BY ano), 0),
        2
    ) AS crescimento_yoy_pct
FROM receita_anual_canal
ORDER BY nome_canal, ano;

-- 5B: Crescimento YoY por Categoria
WITH receita_anual_cat AS (
    SELECT
        p.categoria,
        YEAR(f.data_venda) AS ano,
        ROUND(SUM(f.valor_total), 2) AS receita_ano
    FROM fato_vendas f
    JOIN dim_produto p ON f.id_produto = p.id_produto
    GROUP BY p.categoria, YEAR(f.data_venda)
)
SELECT
    categoria,
    ano,
    receita_ano,
    LAG(receita_ano) OVER (PARTITION BY categoria ORDER BY ano) AS receita_ano_anterior,
    ROUND(
        100.0 * (receita_ano - LAG(receita_ano) OVER (PARTITION BY categoria ORDER BY ano))
        / NULLIF(LAG(receita_ano) OVER (PARTITION BY categoria ORDER BY ano), 0),
        2
    ) AS crescimento_yoy_pct
FROM receita_anual_cat
ORDER BY categoria, ano;