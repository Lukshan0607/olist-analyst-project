-- ============================================================
-- OLIST E-COMMERCE PROJECT — FULL SQL SCRIPT
-- Run CREATE TABLE statements first (in order), then import CSVs,
-- then run the ANALYSIS QUERIES section.
-- ============================================================


-- ============================================================
-- SECTION 1: CREATE TABLES  (run in this order — order matters
-- because of foreign key references)
-- ============================================================

-- 1. Customers
CREATE TABLE customers (
    customer_id             VARCHAR(50) PRIMARY KEY,
    customer_unique_id      VARCHAR(50),
    customer_zip_code_prefix VARCHAR(10),
    customer_city           VARCHAR(100),
    customer_state          VARCHAR(5)
);

-- 2. Sellers
CREATE TABLE sellers (
    seller_id               VARCHAR(50) PRIMARY KEY,
    seller_zip_code_prefix  VARCHAR(10),
    seller_city             VARCHAR(100),
    seller_state            VARCHAR(5)
);

-- 3. Product category name translation (Portuguese -> English)
CREATE TABLE product_category_translation (
    product_category_name          VARCHAR(100) PRIMARY KEY,
    product_category_name_english  VARCHAR(100)
);

-- 4. Products
CREATE TABLE products (
    product_id                  VARCHAR(50) PRIMARY KEY,
    product_category_name       VARCHAR(100),
    product_name_lenght         INTEGER,
    product_description_lenght  INTEGER,
    product_photos_qty          INTEGER,
    product_weight_g            NUMERIC,
    product_length_cm           NUMERIC,
    product_height_cm           NUMERIC,
    product_width_cm            NUMERIC
);

-- 5. Orders
CREATE TABLE orders (
    order_id                        VARCHAR(50) PRIMARY KEY,
    customer_id                     VARCHAR(50) REFERENCES customers(customer_id),
    order_status                    VARCHAR(30),
    order_purchase_timestamp        TIMESTAMP,
    order_approved_at               TIMESTAMP,
    order_delivered_carrier_date    TIMESTAMP,
    order_delivered_customer_date   TIMESTAMP,
    order_estimated_delivery_date   TIMESTAMP
);

-- 6. Order items (one row per product within an order)
CREATE TABLE order_items (
    order_id            VARCHAR(50) REFERENCES orders(order_id),
    order_item_id        INTEGER,
    product_id           VARCHAR(50) REFERENCES products(product_id),
    seller_id             VARCHAR(50) REFERENCES sellers(seller_id),
    shipping_limit_date  TIMESTAMP,
    price                NUMERIC(10,2),
    freight_value        NUMERIC(10,2),
    PRIMARY KEY (order_id, order_item_id)
);

-- 7. Order payments (an order can have multiple payment rows)
CREATE TABLE order_payments (
    order_id              VARCHAR(50) REFERENCES orders(order_id),
    payment_sequential    INTEGER,
    payment_type          VARCHAR(30),
    payment_installments  INTEGER,
    payment_value         NUMERIC(10,2),
    PRIMARY KEY (order_id, payment_sequential)
);

-- 8. Order reviews
CREATE TABLE order_reviews (
    review_id                 VARCHAR(50) PRIMARY KEY,
    order_id                  VARCHAR(50) REFERENCES orders(order_id),
    review_score              INTEGER,
    review_comment_title      TEXT,
    review_comment_message    TEXT,
    review_creation_date      TIMESTAMP,
    review_answer_timestamp   TIMESTAMP
);

-- 9. Geolocation (large table, not required for core KPIs but useful for maps)
CREATE TABLE geolocation (
    geolocation_zip_code_prefix VARCHAR(10),
    geolocation_lat              NUMERIC,
    geolocation_lng              NUMERIC,
    geolocation_city             VARCHAR(100),
    geolocation_state            VARCHAR(5)
);


-- ============================================================
-- SECTION 2: IMPORT CSVs HERE
-- Use DBeaver's "Import Data" wizard on each table (see guide, Part D)
-- or the COPY command:
-- COPY customers FROM '/full/path/to/olist_customers_dataset.csv' DELIMITER ',' CSV HEADER;
-- (repeat for each table)
-- ============================================================


-- ============================================================
-- SECTION 3: ANALYSIS QUERIES
-- Run these one at a time and export each result set to CSV.
-- ============================================================

-- --------------------------------------------------------------
-- Query 1: Monthly Revenue Trend
-- Revenue = sum of item prices (excludes freight) for delivered orders
-- --------------------------------------------------------------
SELECT
    DATE_TRUNC('month', o.order_purchase_timestamp) AS order_month,
    COUNT(DISTINCT o.order_id)                       AS total_orders,
    ROUND(SUM(oi.price)::numeric, 2)                 AS total_revenue,
    ROUND(AVG(oi.price)::numeric, 2)                 AS avg_item_price
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.order_status NOT IN ('canceled', 'unavailable')
GROUP BY DATE_TRUNC('month', o.order_purchase_timestamp)
ORDER BY order_month;


-- --------------------------------------------------------------
-- Query 2: Top 10 Product Categories by Revenue
-- --------------------------------------------------------------
SELECT
    COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS category,
    COUNT(DISTINCT oi.order_id)          AS num_orders,
    ROUND(SUM(oi.price)::numeric, 2)     AS total_revenue,
    ROUND(AVG(oi.price)::numeric, 2)     AS avg_price
FROM order_items oi
JOIN products p ON p.product_id = oi.product_id
LEFT JOIN product_category_translation t ON t.product_category_name = p.product_category_name
GROUP BY COALESCE(t.product_category_name_english, p.product_category_name, 'unknown')
ORDER BY total_revenue DESC
LIMIT 10;


-- --------------------------------------------------------------
-- Query 3: Average Delivery Time vs Review Score
-- Buckets delivery speed and shows average review score per bucket
-- --------------------------------------------------------------
WITH delivery_calc AS (
    SELECT
        o.order_id,
        r.review_score,
        EXTRACT(DAY FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) AS delivery_days
    FROM orders o
    JOIN order_reviews r ON r.order_id = o.order_id
    WHERE o.order_delivered_customer_date IS NOT NULL
)
SELECT
    CASE
        WHEN delivery_days <= 3  THEN '0-3 days'
        WHEN delivery_days <= 7  THEN '4-7 days'
        WHEN delivery_days <= 14 THEN '8-14 days'
        WHEN delivery_days <= 30 THEN '15-30 days'
        ELSE '30+ days'
    END AS delivery_bucket,
    COUNT(*)                          AS num_orders,
    ROUND(AVG(review_score)::numeric, 2) AS avg_review_score
FROM delivery_calc
GROUP BY delivery_bucket
ORDER BY MIN(delivery_days);


-- --------------------------------------------------------------
-- Query 4: Late Delivery Rate by Customer State
-- "Late" = delivered after the estimated delivery date
-- --------------------------------------------------------------
SELECT
    c.customer_state,
    COUNT(*) AS total_delivered_orders,
    SUM(CASE WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 ELSE 0 END) AS late_orders,
    ROUND(
        100.0 * SUM(CASE WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 ELSE 0 END)
        / COUNT(*), 2
    ) AS late_delivery_pct
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
WHERE o.order_delivered_customer_date IS NOT NULL
GROUP BY c.customer_state
ORDER BY late_delivery_pct DESC;


-- --------------------------------------------------------------
-- Query 5: Payment Type Distribution and Average Installments
-- --------------------------------------------------------------
SELECT
    payment_type,
    COUNT(*)                              AS num_payments,
    ROUND(AVG(payment_installments)::numeric, 2) AS avg_installments,
    ROUND(AVG(payment_value)::numeric, 2)        AS avg_payment_value,
    ROUND(SUM(payment_value)::numeric, 2)        AS total_payment_value
FROM order_payments
GROUP BY payment_type
ORDER BY total_payment_value DESC;


-- --------------------------------------------------------------
-- Query 6: Customer RFM Segmentation
-- Recency = days since last order, Frequency = order count,
-- Monetary = total spend. Quartiles (1=lowest, 4=highest) combined
-- into a simple segment label.
-- --------------------------------------------------------------
WITH customer_orders AS (
    SELECT
        c.customer_unique_id,
        o.order_id,
        o.order_purchase_timestamp,
        p.payment_value
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    JOIN order_payments p ON p.order_id = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
rfm_base AS (
    SELECT
        customer_unique_id,
        MAX(order_purchase_timestamp) AS last_order_date,
        COUNT(DISTINCT order_id)      AS frequency,
        SUM(payment_value)            AS monetary
    FROM customer_orders
    GROUP BY customer_unique_id
),
rfm_calc AS (
    SELECT
        customer_unique_id,
        (SELECT MAX(order_purchase_timestamp) FROM customer_orders) - last_order_date AS recency_interval,
        frequency,
        monetary
    FROM rfm_base
),
rfm_scored AS (
    SELECT
        customer_unique_id,
        EXTRACT(DAY FROM recency_interval) AS recency_days,
        frequency,
        monetary,
        NTILE(4) OVER (ORDER BY EXTRACT(DAY FROM recency_interval) DESC) AS r_score, -- more recent = higher score
        NTILE(4) OVER (ORDER BY frequency ASC)                            AS f_score,
        NTILE(4) OVER (ORDER BY monetary ASC)                             AS m_score
    FROM rfm_calc
)
SELECT
    customer_unique_id,
    recency_days,
    frequency,
    ROUND(monetary::numeric, 2) AS monetary,
    r_score, f_score, m_score,
    CASE
        WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Champions'
        WHEN r_score >= 3 AND f_score <= 2                  THEN 'New / Promising'
        WHEN r_score <= 2 AND f_score >= 3 AND m_score >= 3  THEN 'At Risk (High Value)'
        WHEN r_score <= 2 AND f_score <= 2                   THEN 'Lost / Churned'
        ELSE 'Regular'
    END AS rfm_segment
FROM rfm_scored
ORDER BY monetary DESC;





SELECT COUNT(*) FROM customers;
SELECT COUNT(*) FROM geolocation;
TRUNCATE TABLE order_items RESTART IDENTITY CASCADE;



TRUNCATE TABLE order_reviews RESTART IDENTITY CASCADE;


COPY order_reviews (
    review_id, 
    order_id, 
    review_score, 
    review_comment_title, 
    review_comment_message, 
    review_creation_date, 
    review_answer_timestamp
)
FROM 'C:\olist-analyst-project\01_raw_data\olist_order_reviews_dataset.csv'
WITH (
    FORMAT CSV, 
    HEADER true, 
    ENCODING 'utf8'
);



CREATE TEMP TABLE staging_order_reviews (
    review_id                 VARCHAR(50),
    order_id                  VARCHAR(50),
    review_score              INTEGER,
    review_comment_title      TEXT,
    review_comment_message    TEXT,
    review_creation_date      TIMESTAMP,
    review_answer_timestamp   TIMESTAMP
);


COPY staging_order_reviews (
    review_id, 
    order_id, 
    review_score, 
    review_comment_title, 
    review_comment_message, 
    review_creation_date, 
    review_answer_timestamp
)
FROM 'C:\olist-analyst-project\01_raw_data\olist_order_reviews_dataset.csv'
WITH (
    FORMAT CSV, 
    HEADER true, 
    ENCODING 'utf8'
);


TRUNCATE TABLE order_reviews RESTART IDENTITY CASCADE;


INSERT INTO order_reviews
SELECT * FROM staging_order_reviews
ON CONFLICT (review_id) DO NOTHING;


DROP TABLE staging_order_reviews;


SELECT COUNT(*) FROM order_reviews;



SELECT COUNT(*) FROM customers;      --  ~99,441
SELECT COUNT(*) FROM orders;         --  ~99,441
SELECT COUNT(*) FROM order_items;    --  ~112,650
SELECT COUNT(*) FROM order_payments; --  ~103,886
SELECT COUNT(*) FROM order_reviews;  --  ~99,224
SELECT COUNT(*) FROM products;       --  ~32,951
SELECT COUNT(*) FROM sellers;        --  ~3,095


