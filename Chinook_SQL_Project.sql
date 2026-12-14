/* =====================================================================
   CHINOOK MUSIC STORE — STUDENT ANSWER TEMPLATE
   ===================================================================== */

-- OPTIMIZATION NOTES (updated version)
-- * Revised O4, O7-O9, O12 and S1, S3-S7 to reduce redundant work and/or
--   correct aggregation logic.
-- * S3 now aggregates invoice totals separately from invoice-line quantities,
--   preventing invoice totals from being multiplied by the number of tracks.
-- * S1 now ranks USA revenue in descending order, matching the USA-focused
--   recommendation question.
-- * Validate execution plans with EXPLAIN ANALYZE on your MySQL version;
--   a CTE improves clarity/reuse but is not automatically faster.
-- * Run each query and compare its output with the task sheet before updating
--   screenshots, result tables, explanations, or presentation charts.

USE chinook;


/* =====================================================================
   OBJECTIVE QUESTIONS
   ===================================================================== */

-- O1
-- Does any table have missing values or duplicates? If yes how would you
-- handle it ?

-- Duplicate primary-key check on customer (expect 0 rows -> no duplicate PKs)

SELECT customer_id, COUNT(*) AS cnt
FROM customer
GROUP BY customer_id
HAVING COUNT(*) > 1;


-- NULL profile - customer table

SELECT
    SUM(CASE WHEN company     IS NULL THEN 1 ELSE 0 END) AS null_company,
    SUM(CASE WHEN state       IS NULL THEN 1 ELSE 0 END) AS null_state,
    SUM(CASE WHEN postal_code IS NULL THEN 1 ELSE 0 END) AS null_postal_code,
    SUM(CASE WHEN phone       IS NULL THEN 1 ELSE 0 END) AS null_phone,
    SUM(CASE WHEN fax         IS NULL THEN 1 ELSE 0 END) AS null_fax
FROM customer;

-- NULL profile - track table

SELECT
    SUM(CASE WHEN composer IS NULL THEN 1 ELSE 0 END) AS null_composer,
    SUM(CASE WHEN album_id IS NULL THEN 1 ELSE 0 END) AS null_album_id,
    SUM(CASE WHEN genre_id IS NULL THEN 1 ELSE 0 END) AS null_genre_id
FROM track;



-- O2
-- Find the top-selling tracks and top artist in the USA and identify their
-- most famous genres.

-- Top 5 selling tracks in the USA

SELECT
    t.name  AS track_name,
    ar.name AS artist_name,
    g.name  AS genre_name,
    ROUND(SUM(il.unit_price * il.quantity), 2) AS revenue,
    SUM(il.quantity) AS units_sold
FROM invoice_line il
JOIN invoice i  ON i.invoice_id = il.invoice_id
JOIN track   t  ON t.track_id   = il.track_id
LEFT JOIN album  al ON al.album_id  = t.album_id
LEFT JOIN artist ar ON ar.artist_id = al.artist_id
LEFT JOIN genre  g  ON g.genre_id   = t.genre_id
WHERE i.billing_country = 'USA'
GROUP BY t.track_id, t.name, ar.name, g.name
ORDER BY revenue DESC, units_sold DESC
LIMIT 5;


-- Top 5 artists in the USA by revenue
SELECT
    ar.name AS artist_name,
    ROUND(SUM(il.unit_price * il.quantity), 2) AS revenue,
    SUM(il.quantity) AS units_sold
FROM invoice_line il
JOIN invoice i  ON i.invoice_id = il.invoice_id
JOIN track   t  ON t.track_id   = il.track_id
LEFT JOIN album  al ON al.album_id  = t.album_id
LEFT JOIN artist ar ON ar.artist_id = al.artist_id
WHERE i.billing_country = 'USA'
GROUP BY ar.artist_id, ar.name
ORDER BY revenue DESC, units_sold DESC
LIMIT 5;


-- O3
-- What is the customer demographic breakdown (age, gender, location) of
-- Chinook's customer base?
-- Note: the customer table stores no age/date-of-birth or gender columns,
-- so the only demographic dimension available in this schema is location.

-- Customers by country/state/city
SELECT country, state, city, COUNT(*) AS customer_count
FROM customer
GROUP BY country, state, city
ORDER BY country, state, city;

-- Customers per country
SELECT country, COUNT(*) AS customer_count
FROM customer
GROUP BY country
ORDER BY customer_count DESC, country;


-- O4
-- Calculate the total revenue and number of invoices for each country, state,
-- and city:

SELECT
    billing_country AS country,
    billing_state   AS state,
    billing_city    AS city,
    COUNT(*)                   AS num_invoices,
    ROUND(SUM(total), 2)        AS total_revenue
FROM invoice
GROUP BY billing_country, billing_state, billing_city
ORDER BY billing_country, billing_state, billing_city;


-- O5
-- Find the top 5 customers by total revenue in each country

WITH cust_rev AS (
    SELECT
        c.country,
        c.customer_id,
        CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
        SUM(i.total) AS total_revenue
    FROM customer c
    JOIN invoice i ON i.customer_id = c.customer_id
    GROUP BY c.country, c.customer_id, c.first_name, c.last_name
),
ranked AS (
    SELECT
        country,
        customer_name,
        ROUND(total_revenue, 2) AS total_revenue,
        RANK() OVER (PARTITION BY country ORDER BY total_revenue DESC) AS rnk
    FROM cust_rev
)
SELECT country, customer_name, total_revenue, rnk
FROM ranked
WHERE rnk <= 5
ORDER BY country, rnk;


-- O6
-- Identify the top-selling track for each customer

WITH cust_track AS (
    SELECT
        i.customer_id,
        t.track_id,
        t.name AS track_name,
        SUM(il.quantity) AS units
    FROM invoice_line il
    JOIN invoice i ON i.invoice_id = il.invoice_id
    JOIN track   t ON t.track_id   = il.track_id
    GROUP BY i.customer_id, t.track_id, t.name
),
ranked AS (
    SELECT
        customer_id,
        track_name,
        units,
        ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY units DESC, track_name ASC) AS rn
    FROM cust_track
)
SELECT customer_id, track_name, units
FROM ranked
WHERE rn = 1
ORDER BY customer_id;


-- O7
-- Are there any patterns or trends in customer purchasing behavior (e.g.,
-- frequency of purchases, preferred payment methods, average order value)?
-- Note: the schema has no payment-method column, so this focuses on order
-- value, purchase frequency and basket size.

-- Store-wide averages
WITH invoice_stats AS (
    SELECT
        COUNT(*) AS invoice_count,
        AVG(total) AS avg_order_value
    FROM invoice
),
line_stats AS (
    SELECT COUNT(*) AS invoice_line_count
    FROM invoice_line
),
customer_stats AS (
    SELECT COUNT(*) AS customer_count
    FROM customer
)
SELECT
    ROUND(ins.avg_order_value, 2) AS avg_order_value,
    ROUND(ins.invoice_count * 1.0 / NULLIF(cs.customer_count, 0), 2)
        AS avg_invoices_per_customer,
    ROUND(ls.invoice_line_count * 1.0 / NULLIF(ins.invoice_count, 0), 2)
        AS avg_tracks_per_invoice
FROM invoice_stats ins
CROSS JOIN line_stats ls
CROSS JOIN customer_stats cs;

-- Per-customer behavior profile
WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
)
SELECT
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    COUNT(*) AS num_orders,
    ROUND(AVG(i.total), 2) AS avg_order_value,
    ROUND(SUM(i.total), 2) AS total_spend,
    DATEDIFF(ld.max_date, MIN(i.invoice_date)) AS tenure_days
FROM customer c
JOIN invoice i ON i.customer_id = c.customer_id
CROSS JOIN latest_date ld
GROUP BY c.customer_id, c.first_name, c.last_name, ld.max_date
ORDER BY c.customer_id;


-- O8
-- What is the customer churn rate?
-- Definition used: a customer is "churned" if their most recent purchase
-- was more than 3 months before the latest invoice date in the dataset
-- (2020-12-30), consistent with the "last 3 months" window used in O12.

WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
customer_last_purchase AS (
    SELECT
        customer_id,
        MAX(invoice_date) AS last_purchase_date
    FROM invoice
    GROUP BY customer_id
),
churn AS (
    SELECT COUNT(*) AS churned_customers
    FROM customer_last_purchase clp
    CROSS JOIN latest_date ld
    WHERE clp.last_purchase_date < DATE_SUB(ld.max_date, INTERVAL 3 MONTH)
),
customer_count AS (
    SELECT COUNT(*) AS total_customers
    FROM customer
)
SELECT
    cc.total_customers,
    ch.churned_customers,
    ROUND(ch.churned_customers * 100.0 / NULLIF(cc.total_customers, 0), 2)
        AS churn_rate_pct
FROM customer_count cc
CROSS JOIN churn ch;


-- O9
-- Calculate the percentage of total sales contributed by each genre in the
-- USA and identify the best-selling genres and artists.

WITH usa_genre AS (
    SELECT
        g.genre_id,
        g.name AS genre,
        SUM(il.unit_price * il.quantity) AS genre_revenue
    FROM invoice_line il
    JOIN invoice i ON i.invoice_id = il.invoice_id
    JOIN track t ON t.track_id = il.track_id
    JOIN genre g ON g.genre_id = t.genre_id
    WHERE i.billing_country = 'USA'
    GROUP BY g.genre_id, g.name
)
SELECT
    genre,
    ROUND(genre_revenue, 2) AS genre_revenue,
    ROUND(
        genre_revenue * 100.0 / NULLIF(SUM(genre_revenue) OVER (), 0),
        2
    ) AS pct_of_usa_sales
FROM usa_genre
ORDER BY genre_revenue DESC;


-- O10
-- Find customers who have purchased tracks from at least 3 different genres

SELECT
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    COUNT(DISTINCT t.genre_id) AS distinct_genres
FROM customer c
JOIN invoice i      ON i.customer_id  = c.customer_id
JOIN invoice_line il ON il.invoice_id = i.invoice_id
JOIN track t         ON t.track_id    = il.track_id
GROUP BY c.customer_id, c.first_name, c.last_name
HAVING COUNT(DISTINCT t.genre_id) >= 3
ORDER BY c.customer_id;


-- O11
-- Rank genres based on their sales performance in the USA

WITH usa_genre AS (
    SELECT
        g.name AS genre,
        SUM(il.unit_price * il.quantity) AS revenue
    FROM invoice_line il
    JOIN invoice i ON i.invoice_id = il.invoice_id
    JOIN track   t ON t.track_id   = il.track_id
    JOIN genre   g ON g.genre_id   = t.genre_id
    WHERE i.billing_country = 'USA'
    GROUP BY g.genre_id, g.name
)
SELECT
    genre,
    ROUND(revenue, 2) AS revenue,
    RANK() OVER (ORDER BY revenue DESC) AS sales_rank
FROM usa_genre
ORDER BY sales_rank;


-- O12
-- Identify customers who have not made a purchase in the last 3 months

WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
customer_last_purchase AS (
    SELECT
        customer_id,
        MAX(invoice_date) AS last_purchase_date
    FROM invoice
    GROUP BY customer_id
)
SELECT
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.country,
    clp.last_purchase_date
FROM customer c
JOIN customer_last_purchase clp
    ON clp.customer_id = c.customer_id
CROSS JOIN latest_date ld
WHERE clp.last_purchase_date < DATE_SUB(ld.max_date, INTERVAL 3 MONTH)
ORDER BY c.customer_id;



/* =====================================================================
   SUBJECTIVE QUESTIONS
   ===================================================================== */

-- S1
-- Recommend the three albums from the new record label that should be
-- prioritised for advertising and promotion in the USA based on genre
-- sales analysis.


SELECT
    al.title,
    ar.name AS artist,
    g.name AS genre,
    ROUND(
        SUM(
            CASE
                WHEN i.billing_country = 'USA'
                THEN il.unit_price * il.quantity
                ELSE 0
            END
        ), 2
    ) AS revenue_to_date,
    COUNT(DISTINCT t.track_id) AS num_tracks
FROM album al
JOIN artist ar ON ar.artist_id = al.artist_id
JOIN track t ON t.album_id = al.album_id
JOIN genre g ON g.genre_id = t.genre_id
LEFT JOIN invoice_line il ON il.track_id = t.track_id
LEFT JOIN invoice i ON i.invoice_id = il.invoice_id
WHERE g.name IN ('Rock', 'Alternative & Punk', 'Metal')
GROUP BY al.album_id, al.title, ar.name, g.name
ORDER BY revenue_to_date DESC, num_tracks DESC
LIMIT 3;


-- S2
-- Determine the top-selling genres in countries other than the USA and
-- identify any commonalities or differences.

SELECT
    g.name AS genre,
    ROUND(SUM(il.unit_price * il.quantity), 2) AS revenue
FROM invoice_line il
JOIN invoice i ON i.invoice_id = il.invoice_id
JOIN track   t ON t.track_id   = il.track_id
JOIN genre   g ON g.genre_id   = t.genre_id
WHERE i.billing_country <> 'USA'
GROUP BY g.genre_id, g.name
ORDER BY revenue DESC;



-- S3
-- Customer Purchasing Behavior Analysis: How do the purchasing habits
-- (frequency, basket size, spending amount) of long-term customers differ
-- from those of new customers? What insights can these patterns provide
-- about customer loyalty and retention strategies?


WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
customer_orders AS (
    SELECT
        customer_id,
        COUNT(*) AS num_orders,
        SUM(total) AS total_spend,
        MIN(invoice_date) AS first_purchase
    FROM invoice
    GROUP BY customer_id
),
customer_tracks AS (
    SELECT
        i.customer_id,
        SUM(il.quantity) AS total_tracks
    FROM invoice i
    JOIN invoice_line il ON il.invoice_id = i.invoice_id
    GROUP BY i.customer_id
),
customer_summary AS (
    SELECT
        co.customer_id,
        DATEDIFF(ld.max_date, co.first_purchase) AS tenure_days,
        co.num_orders,
        co.total_spend,
        ct.total_tracks
    FROM customer_orders co
    JOIN customer_tracks ct ON ct.customer_id = co.customer_id
    CROSS JOIN latest_date ld
),
tiled AS (
    SELECT
        customer_summary.*,
        NTILE(2) OVER (ORDER BY tenure_days) AS half
    FROM customer_summary
)
SELECT
    CASE WHEN half = 2 THEN 'long_term' ELSE 'newer' END AS segment,
    COUNT(*) AS num_customers,
    ROUND(AVG(num_orders), 2) AS avg_orders,
    ROUND(AVG(total_tracks * 1.0 / NULLIF(num_orders, 0)), 2) AS avg_basket_size,
    ROUND(AVG(total_spend), 2) AS avg_total_spend
FROM tiled
GROUP BY segment;



-- S4
-- Product Affinity Analysis: Which music genres, artists, or albums are
-- frequently purchased together by customers? How can this information
-- guide product recommendations and cross-selling initiatives?

-- Genre pairs that co-occur most often within the same invoice
WITH invoice_genres AS (
    SELECT DISTINCT
        il.invoice_id,
        t.genre_id
    FROM invoice_line il
    JOIN track t ON t.track_id = il.track_id
    WHERE t.genre_id IS NOT NULL
)
SELECT
    g1.name AS genre_a,
    g2.name AS genre_b,
    COUNT(*) AS invoices_together
FROM invoice_genres x
JOIN invoice_genres y
    ON y.invoice_id = x.invoice_id
    AND y.genre_id > x.genre_id
JOIN genre g1 ON g1.genre_id = x.genre_id
JOIN genre g2 ON g2.genre_id = y.genre_id
GROUP BY g1.name, g2.name
ORDER BY invoices_together DESC
LIMIT 10;



-- S5
-- Regional Market Analysis: Do customer purchasing behaviors and churn rates
-- vary across different geographic regions or store locations? How might
-- these correlate with local demographic or economic factors?

WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
cust_country AS (
    SELECT
        c.customer_id,
        c.country,
        MAX(i.invoice_date) AS last_purchase,
        SUM(i.total) AS spend
    FROM customer c
    JOIN invoice i ON i.customer_id = c.customer_id
    GROUP BY c.customer_id, c.country
),
country_summary AS (
    SELECT
        cc.country,
        COUNT(*) AS customers,
        SUM(
            CASE
                WHEN cc.last_purchase < DATE_SUB(ld.max_date, INTERVAL 3 MONTH)
                THEN 1 ELSE 0
            END
        ) AS churned,
        AVG(cc.spend) AS avg_total_spend
    FROM cust_country cc
    CROSS JOIN latest_date ld
    GROUP BY cc.country
)
SELECT
    country,
    customers,
    churned,
    ROUND(churned * 100.0 / NULLIF(customers, 0), 1) AS churn_pct,
    ROUND(avg_total_spend, 2) AS avg_total_spend
FROM country_summary
ORDER BY customers DESC;



-- S6
-- Customer Risk Profiling: Based on customer profiles (age, gender, location,
-- purchase history), which customer segments are more likely to churn or
-- pose a higher risk of reduced spending? What factors contribute to this
-- risk?

-- Note: the schema has no age/gender fields, so risk is profiled on
-- location and purchase history only.
WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
cust AS (
    SELECT
        c.customer_id,
        c.country,
        MAX(i.invoice_date) AS last_purchase,
        COUNT(*) AS orders,
        SUM(i.total) AS spend
    FROM customer c
    JOIN invoice i ON i.customer_id = c.customer_id
    GROUP BY c.customer_id, c.country
)
SELECT
    CASE
        WHEN cust.last_purchase < DATE_SUB(ld.max_date, INTERVAL 3 MONTH)
        THEN 'churned'
        ELSE 'active'
    END AS status,
    COUNT(*) AS num_customers,
    ROUND(AVG(cust.orders), 2) AS avg_orders,
    ROUND(AVG(cust.spend), 2) AS avg_spend
FROM cust
CROSS JOIN latest_date ld
GROUP BY status;



-- S7
-- Customer Lifetime Value Modeling: How can you leverage customer data
-- (tenure, purchase history, engagement) to predict the lifetime value of
-- different customer segments? This could inform targeted marketing and
-- loyalty program strategies. Can you observe any common characteristics
-- or purchase patterns among customers who have stopped purchasing?

WITH latest_date AS (
    SELECT MAX(invoice_date) AS max_date
    FROM invoice
),
customer_value AS (
    SELECT
        c.customer_id,
        CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
        COUNT(*) AS num_orders,
        SUM(i.total) AS total_spend,
        DATEDIFF(ld.max_date, MIN(i.invoice_date)) AS tenure_days
    FROM customer c
    JOIN invoice i ON i.customer_id = c.customer_id
    CROSS JOIN latest_date ld
    GROUP BY c.customer_id, c.first_name, c.last_name, ld.max_date
)
SELECT
    customer_id,
    customer_name,
    num_orders,
    ROUND(total_spend, 2) AS total_spend,
    tenure_days,
    ROUND(total_spend / NULLIF(tenure_days, 0) * 365, 2) AS annualised_value
FROM customer_value
ORDER BY annualised_value DESC
LIMIT 10;



-- S8
-- If data on promotional campaigns (discounts, events, email marketing) is
-- available, how could you measure their impact on customer acquisition,
-- retention, and overall sales?

-- Answer (no campaign data exists in this schema, so this is a proposed
-- measurement approach):
-- 1. Acquisition: tag each new customer record with the campaign/channel
--    that brought them in, then compare new-customer counts and their
--    first-90-day spend across campaigns vs. an organic (no-campaign)
--    baseline.
-- 2. Retention: run a pre/post comparison of each customer's purchase
--    frequency (orders per month) and churn flag (as computed in O8/O12)
--    for a window before vs. after they were exposed to a campaign, ideally
--    against a control group that wasn't targeted in the same period.
-- 3. Sales lift: compare total_revenue and avg_order_value (as in O4/O7)
--    for the promoted period/segment against a comparable prior period or
--    an untargeted control group, and attribute the difference (net of
--    seasonality) to the campaign.
-- 4. Tie it together with a campaign_id/customer_id linking table so every
--    invoice can be traced back to the campaign (if any) that influenced
--    it, enabling revenue-per-campaign and ROI (revenue lift / campaign
--    cost) calculations.


-- S9
-- How would you approach this problem, if the objective and subjective
-- questions weren't given?

-- Answer:
-- 1. Understand the business context and goal (grow physical-music-market
--    strategy for Chinook) before touching SQL.
-- 2. Explore the schema and data quality first: table relationships, row
--    counts, NULLs, duplicates, and the grain of each table (as in O1).
-- 3. Profile the data along its natural dimensions - time (invoice_date),
--    geography (country/state/city), product (genre/artist/album/track),
--    and customer - to see where the volume and revenue concentrate.
-- 4. Formulate business questions from that exploration: who buys, what do
--    they buy, where, how often, and who has stopped buying - essentially
--    reconstructing the objective questions from first principles.
-- 5. Quantify revenue, customer and product patterns (top sellers, revenue
--    by geography, churn, genre mix) the way O2-O12 do.
-- 6. Translate each finding into a specific, actionable recommendation for
--    management (promotion targeting, regional strategy, retention plays),
--    the way the subjective questions require, and back every
--    recommendation with the underlying query and numbers.
-- 7. Package the findings into a presentation with visuals/tables geared to
--    a non-technical audience, exactly as the submission asks for.


-- S10
-- How can you alter the "Albums" table to add a new column named
-- "ReleaseYear" of type INTEGER to store the release year of each album?

ALTER TABLE album ADD COLUMN ReleaseYear INT;


-- S11
-- Chinook is interested in understanding the purchasing behavior of customers
-- based on their geographical location. They want to know the average
-- total amount spent by customers from each country, along with the number
-- of customers and the average number of tracks purchased per customer.
-- Write an SQL query to provide this information.

WITH cust_spend AS (
    SELECT c.customer_id, c.country, SUM(i.total) AS total_spend
    FROM customer c
    JOIN invoice i ON i.customer_id = c.customer_id
    GROUP BY c.customer_id, c.country
),
cust_tracks AS (
    SELECT c.customer_id, SUM(il.quantity) AS tracks_purchased
    FROM customer c
    JOIN invoice i       ON i.customer_id  = c.customer_id
    JOIN invoice_line il ON il.invoice_id  = i.invoice_id
    GROUP BY c.customer_id
)
SELECT
    cs.country,
    COUNT(*) AS num_customers,
    ROUND(AVG(cs.total_spend), 2) AS avg_total_spent,
    ROUND(AVG(ct.tracks_purchased), 2) AS avg_tracks_purchased
FROM cust_spend cs
JOIN cust_tracks ct ON ct.customer_id = cs.customer_id
GROUP BY cs.country
ORDER BY avg_total_spent DESC;



/* ===================================== END OF FILE ===================================== */
