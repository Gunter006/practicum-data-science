/* Проект «Секреты Тёмнолесья»
 * Цель проекта: изучить влияние характеристик игроков и их игровых персонажей 
 * на покупку внутриигровой валюты «райские лепестки», а также оценить 
 * активность игроков при совершении внутриигровых покупок
 * 
 * Автор: Линдберг Илья
 * Дата: 26.03.2026
*/

-- Часть 1. Исследовательский анализ данных
-- Задача 1. Исследование доли платящих игроков

-- 1.1. Доля платящих пользователей по всем данным:

SELECT 
	COUNT(id) AS count_all_players, 
	SUM(payer) AS count_payers,
	ROUND(AVG(payer), 3) AS payers_ratio 
FROM fantasy.users;
	
-- 1.2. Доля платящих пользователей в разрезе расы персонажа:
-- Напишите ваш запрос здесь

SELECT DISTINCT
	race,
	SUM(payer) AS count_payers_on_races, 
	COUNT(id) AS count_all_players_on_races, 
	ROUND(AVG(payer), 3) AS ratio_payers_on_races
FROM fantasy.users AS u 
JOIN fantasy.race AS r ON u.race_id = r.race_id
GROUP BY race
ORDER BY ratio_payers_on_races DESC;

-- Задача 2. Исследование внутриигровых покупок
-- 2.1. Статистические показатели по полю amount:

SELECT 
	COUNT(amount) AS count_transactions,
	SUM(amount) AS sum_transactions,
	MIN(amount) AS min_transaction,
	MAX(amount) AS max_transaction,
	ROUND(AVG(amount)::numeric, 3) AS avg_transaction,
	ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY amount))::numeric, 3) AS med_transaction, --изменил на непрерывный перцентиль 
	ROUND(STDDEV(amount)::numeric, 3) AS std_transaction
FROM fantasy.events
UNION 
SELECT --доп статистика с исключением нулевых транзакций
	COUNT(amount) AS count_transactions,
	SUM(amount) AS sum_transactions,
	MIN(amount) AS min_transaction,
	MAX(amount) AS max_transaction,
	ROUND(AVG(amount)::numeric, 3) AS avg_transaction,
	ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY amount))::numeric, 3) AS med_transaction,
	ROUND(STDDEV(amount)::numeric, 3) AS std_transaction
FROM fantasy.events
WHERE amount > 0; 

-- 2.2: Аномальные нулевые покупки:

SELECT 
	COUNT(CASE WHEN amount = 0 THEN 1 END) AS count_free_transactions, --посчтиал через применение CASE
	AVG(CASE WHEN amount = 0 THEN 1 ELSE 0 END) AS ratio_free_transactions
FROM fantasy.events;

-- 2.3: Популярные эпические предметы:

WITH ratio_transaction_count_on_items_tab AS ( 
SELECT 
	item_code,
	count_transaction_on_items,
	count_transaction_on_items / count_all_transactions::real AS ratio_transaction_count_on_items
FROM (
	SELECT DISTINCT 
		item_code,
		COUNT(transaction_id) OVER(PARTITION BY item_code) AS count_transaction_on_items,
		COUNT(transaction_id) OVER() AS count_all_transactions
	FROM fantasy.events WHERE amount > 0) AS counts_tab 
),
ratio_buyers_on_items_tab AS(
SELECT
	item_code,
	COUNT(DISTINCT id) / (SELECT COUNT(DISTINCT id) FROM fantasy.events WHERE amount > 0)::real AS ratio_buyers_on_items
FROM fantasy.events WHERE amount > 0
GROUP BY item_code
)
SELECT
	t1.item_code,
	game_items AS item_name, --добавил название предметов
	count_transaction_on_items, 
	ratio_transaction_count_on_items,
	ratio_buyers_on_items 
FROM ratio_transaction_count_on_items_tab AS t1
JOIN ratio_buyers_on_items_tab AS t2 ON t1.item_code = t2.item_code
JOIN fantasy.items AS i ON t1.item_code = i.item_code 
ORDER BY ratio_buyers_on_items DESC;

-- Часть 2. Решение ad hoc-задачbи
-- Задача: Зависимость активности игроков от расы персонажа:

WITH count_players_on_races_tab AS ( 
SELECT 
	race_id,
	COUNT(id) AS count_players_on_races
FROM fantasy.users
GROUP BY race_id
), count_buyers_on_races_tab AS (
SELECT 
	race_id,
	COUNT(DISTINCT e.id) AS count_buyers_on_races
FROM fantasy.events AS e
JOIN fantasy.users AS u ON e.id = u.id
WHERE amount > 0
GROUP BY race_id
), count_payers_on_races_tab AS ( 
SELECT 
	race_id,
	COUNT(DISTINCT e.id) AS count_payers_on_races
FROM fantasy.events AS e 
JOIN fantasy.users AS u ON e.id = u.id
WHERE e.amount > 0 AND payer = 1
GROUP BY race_id 
), avg_info_tab AS ( 
SELECT 
	race_id,
	AVG(count_transactions_on_buyers) AS avg_count_transactions_on_buyers_on_races, 
	AVG(avg_amount_on_buyers) AS avg_avg_amount_on_buyers_on_races,
	AVG(sum_amount_on_buyers) AS avg_sum_amount_on_buyers_on_races 
FROM (SELECT 
		id,
		COUNT(transaction_id) AS count_transactions_on_buyers,
		AVG(amount) AS avg_amount_on_buyers,
		SUM(amount) AS sum_amount_on_buyers
	FROM fantasy.events 
	WHERE amount > 0
	GROUP BY id ) AS i
JOIN fantasy.users AS u ON i.id = u.id
GROUP BY race_id
)
SELECT 
	race,
	count_players_on_races, 
	count_buyers_on_races, 
	ROUND((count_buyers_on_races / count_players_on_races::real)::numeric, 3) AS ratio_buyers_on_races, 
	ROUND((count_payers_on_races / count_buyers_on_races::real)::numeric, 3) AS ratio_payers_on_races, 
	ROUND(avg_count_transactions_on_buyers_on_races::numeric, 1) AS avg_count_transactions_on_buyers_on_races, 
	ROUND(avg_avg_amount_on_buyers_on_races::numeric, 1) AS avg_avg, --среднее среднего
	ROUND((avg_sum_amount_on_buyers_on_races / avg_count_transactions_on_buyers_on_races::real)::numeric, 1) AS correct_avg, --добавил правильное общее среднее
	ROUND(avg_sum_amount_on_buyers_on_races::numeric, 1) AS avg_sum_amount_on_buyers_on_races 
FROM count_players_on_races_tab AS cplort 
JOIN count_buyers_on_races_tab AS cbort ON cplort.race_id = cbort.race_id 
JOIN count_payers_on_races_tab AS cpaort ON cbort.race_id = cpaort.race_id 
JOIN avg_info_tab AS ait ON cpaort.race_id = ait.race_id 
JOIN fantasy.race AS r ON ait.race_id = r.race_id
ORDER BY ratio_buyers_on_races; 
	
	



