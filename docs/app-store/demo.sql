-- Isolated, synthetic data for screenshots and review walkthroughs.
-- Run only in an empty database created for QueryCraft review.
CREATE SCHEMA querycraft_demo;
CREATE TABLE querycraft_demo.customers (
    id bigint PRIMARY KEY,
    name text NOT NULL,
    city text NOT NULL,
    plan text NOT NULL,
    joined_at date NOT NULL
);
COMMENT ON TABLE querycraft_demo.customers IS '演示客户，全部为虚构数据';
COMMENT ON COLUMN querycraft_demo.customers.plan IS '当前方案：免费、月度、年度或永久';
CREATE TABLE querycraft_demo.orders (
    id bigint PRIMARY KEY,
    customer_id bigint REFERENCES querycraft_demo.customers(id),
    total numeric(10,2) NOT NULL,
    status text NOT NULL,
    created_at date NOT NULL
);
INSERT INTO querycraft_demo.customers VALUES
    (1, '林夏', '杭州', '年度', '2026-10-02'),
    (2, 'Alex', '上海', '永久', '2026-10-05'),
    (3, '陈默', '成都', '月度', '2026-10-09'),
    (4, 'Mia', '深圳', '年度', '2026-10-12'),
    (5, '周舟', '北京', '免费', '2026-11-01'),
    (6, 'Jamie', '苏州', '永久', '2026-11-03'),
    (7, '苏晴', '南京', '月度', '2026-11-08'),
    (8, 'Taylor', '厦门', '年度', '2026-11-10');
INSERT INTO querycraft_demo.orders
SELECT n, 1 + (n % 8), round((19 + n * 3.7)::numeric, 2),
       CASE WHEN n % 5 = 0 THEN '待处理' ELSE '已完成' END,
       DATE '2026-11-01' + (n % 20)::integer
FROM generate_series(1, 32) n;
CREATE VIEW querycraft_demo.customer_summary AS
SELECT c.name AS "客户", c.city AS "城市", c.plan AS "方案",
       count(o.id) AS "订单数", sum(o.total) AS "累计金额"
FROM querycraft_demo.customers c
LEFT JOIN querycraft_demo.orders o ON o.customer_id = c.id
GROUP BY c.id, c.name, c.city, c.plan;
CREATE ROLE querycraft_reader LOGIN;
GRANT CONNECT ON DATABASE querycraft_review TO querycraft_reader;
GRANT USAGE ON SCHEMA querycraft_demo TO querycraft_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA querycraft_demo TO querycraft_reader;
ALTER ROLE querycraft_reader SET search_path TO querycraft_demo, public;
