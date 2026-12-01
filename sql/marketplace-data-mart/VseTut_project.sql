--КОММЕНТАРИЙ К КОММЕНТАРИЮ

/* Проект «Разработка витрины и решение ad-hoc задач»
 * Цель проекта: подготовка витрины данных маркетплейса «ВсёТут»
 * и решение четырех ad hoc задач на её основе
 * 
 * Автор: Линдберг Илья
 * Дата: 06.04.2026
*/



/* Часть 1. Разработка витрины данных
 * Напишите ниже запрос для создания витрины данных
*/

WITH filtered_data AS ( 
SELECT *
FROM ds_ecom.users AS u
JOIN ds_ecom.orders AS o ON u.buyer_id = o.buyer_id 
WHERE u.region IN (
SELECT 
	region
FROM ds_ecom.users AS u 
JOIN ds_ecom.orders AS o ON u.buyer_id = o.buyer_id 
WHERE o.order_status IN ('Доставлено', 'Отменено') --добавил фильтрацию по 2 статусам
GROUP BY region 
ORDER BY COUNT(order_id) DESC
LIMIT 3)
AND o.order_status IN ('Доставлено', 'Отменено')
),
basic_info AS ( --1 шаг - базовая информация
SELECT 
	user_id,
	region,
	MIN(order_purchase_ts) AS first_order_ts,
	MAX(order_purchase_ts) AS last_order_ts,
	(MAX(order_purchase_ts) - MIN(order_purchase_ts))::INTERVAL(0) AS lifetime --жизненный цикл сделал со временем и округлил до секунд
FROM filtered_data 
GROUP BY user_id, region
),
orders_info AS ( --2 шаг инфо о заказах
SELECT 
	fd.user_id,
	fd.region,
	COUNT(DISTINCT fd.order_id) AS total_orders,
	AVG(t_or.order_avg_rating) AS avg_order_rating,
	COUNT(t_or.order_id) num_orders_with_rating,
	COUNT(DISTINCT fd.order_id) FILTER (WHERE fd.order_status = 'Отменено') AS num_canceled_orders,
	COUNT(DISTINCT fd.order_id) FILTER (WHERE fd.order_status = 'Отменено')::REAL / COUNT(DISTINCT fd.order_id) AS canceled_orders_ratio
FROM filtered_data AS fd
LEFT JOIN (
SELECT 
	order_id,
	AVG(CASE  --исправил на средний рейтинг для каждого заказа
			WHEN review_score BETWEEN 10 AND 50 THEN review_score/10.0
			ELSE review_score
		END) AS order_avg_rating
FROM ds_ecom.order_reviews
GROUP BY order_id
) AS t_or ON fd.order_id = t_or.order_id
GROUP BY fd.user_id, fd.region
),
payments_info1 AS ( --3 шаг инфо о платежах
SELECT 
	fd.user_id,
	fd.region,
	SUM(order_costs) FILTER (WHERE fd.order_status = 'Доставлено') AS total_order_costs,
	AVG(order_costs) FILTER (WHERE fd.order_status = 'Доставлено') AS avg_order_cost
FROM filtered_data AS fd
LEFT JOIN (
SELECT  
	order_id,
	SUM(price + delivery_cost) AS order_costs
FROM ds_ecom.order_items
GROUP BY order_id) AS oi ON fd.order_id = oi.order_id
GROUP BY fd.user_id, fd.region  
),
payments_info2 AS (
SELECT
	fd.user_id,
	fd.region,
	COUNT(DISTINCT fd.order_id) FILTER (WHERE payment_installments > 1) AS num_installment_orders,
	COUNT(DISTINCT fd.order_id) FILTER (WHERE payment_type = 'промокод') AS num_orders_with_promo
FROM filtered_data AS fd
LEFT JOIN ds_ecom.order_payments AS op ON fd.order_id = op.order_id 
GROUP BY fd.user_id, fd.region  
),
binary_tags AS ( --4 шаг бинарные данные
SELECT
	fd.user_id,
	fd.region,
	CASE
		WHEN COUNT(DISTINCT fd.order_id) FILTER (WHERE payment_type = 'денежный перевод' AND payment_sequential = 1) > 0
		THEN 1
		ELSE 0
	END AS used_money_transfer,
	CASE 
		WHEN COUNT(DISTINCT fd.order_id) FILTER (WHERE payment_installments > 1) > 0
		THEN 1
		ELSE 0
	END AS used_installments,
	CASE
		WHEN COUNT(DISTINCT fd.order_id) FILTER (WHERE order_status = 'Отменено') > 0
		THEN 1
		ELSE 0
	END AS used_cancel
FROM filtered_data AS fd
LEFT JOIN ds_ecom.order_payments AS op ON fd.order_id = op.order_id 
GROUP BY fd.user_id, fd.region
)
SELECT --собираем всё, что было до этого
	bi.user_id,
	bi.region,
	bi.first_order_ts,
	bi.last_order_ts,
	bi.lifetime,
	oi.total_orders,
	oi.avg_order_rating,
	oi.num_orders_with_rating,
	oi.num_canceled_orders,
	oi.canceled_orders_ratio,
	pi1.total_order_costs,
	pi1.avg_order_cost,
	pi2.num_installment_orders,
	pi2.num_orders_with_promo,
	bt.used_money_transfer,
	bt.used_installments,
	bt.used_cancel
FROM basic_info AS bi
JOIN orders_info AS oi ON bi.user_id = oi.user_id AND bi.region = oi.region
JOIN payments_info1 AS pi1 ON bi.user_id = pi1.user_id AND bi.region = pi1.region
JOIN payments_info2 AS pi2 ON bi.user_id = pi2.user_id AND bi.region = pi2.region
JOIN binary_tags AS bt ON bi.user_id = bt.user_id AND bi.region = bt.region
ORDER BY oi.total_orders DESC;


/* Часть 2. Решение ad hoc задач
 * Для каждой задачи напишите отдельный запрос.
 * После каждой задачи оставьте краткий комментарий с выводами по полученным результатам.
*/

/* Задача 1. Сегментация пользователей 
 * Разделите пользователей на группы по количеству совершённых ими заказов.
 * Подсчитайте для каждой группы общее количество пользователей,
 * среднее количество заказов, среднюю стоимость заказа.
 * 
 * Выделите такие сегменты:
 * - 1 заказ — сегмент 1 заказ
 * - от 2 до 5 заказов — сегмент 2-5 заказов
 * - от 6 до 10 заказов — сегмент 6-10 заказов
 * - 11 и более заказов — сегмент 11 и более заказов
*/

SELECT
	CASE 
		WHEN s_total_orders = 1 THEN '1 заказ'
		WHEN s_total_orders BETWEEN 2 AND 5 THEN '2-5 заказов'
		WHEN s_total_orders BETWEEN 6 AND 10 THEN '6-10 заказов'
		WHEN s_total_orders >= 11 THEN '11 и более заказов'
		ELSE 'Неизвестно'  --добавил страховочный else
	END AS customer_group,
	COUNT(user_id) AS count_users,
	ROUND(AVG(s_total_orders), 2) AS avg_orders,
	ROUND(SUM(s_total_order_costs)::NUMERIC / SUM(s_total_orders), 1) AS avg_order_cost
FROM (
SELECT 
	user_id,
	SUM(total_orders) AS s_total_orders,
	SUM(total_order_costs) AS s_total_order_costs
FROM ds_ecom.product_user_features
GROUP BY user_id) AS t 
GROUP BY customer_group
ORDER BY avg_orders;

/* Краткий комментарий с выводами по результатам задачи 1.
 * Абсолютное большинство пользователей сделали лишь 1-2 заказа. 
 * Причём средний чек пользователей с 1 заказом немного больше среднего чека пользователей с 2 заказами
*/



/* Задача 2. Ранжирование пользователей 
 * Отсортируйте пользователей, сделавших 3 заказа и более, по убыванию среднего чека покупки.  
 * Выведите 15 пользователей с самым большим средним чеком среди указанной группы.
*/

SELECT
	ROW_NUMBER() OVER(ORDER BY SUM(total_order_costs)::NUMERIC / SUM(total_orders) DESC) AS nu_rank, --добавил дополнительное поле с ранжированием пользователей по убыванию среднего чека
	user_id,
	ROUND(SUM(total_order_costs)::NUMERIC / SUM(total_orders), 1) AS avg_order_cost,
	SUM(total_orders) AS total_orders --добавил поле с кол-вом заказов
FROM ds_ecom.product_user_features
GROUP BY user_id
HAVING SUM(total_orders) >= 3
ORDER BY avg_order_cost DESC
LIMIT 15;

/* Краткий комментарий с выводами по результатам задачи 2.
 * Значения средней стоимости заказа от пользователй с 3 заказами и более
 * варьируются от 5526р до 14716р у 15 лидеров
*/



/* Задача 3. Статистика по регионам. 
 * Для каждого региона подсчитайте:
 * - общее число клиентов и заказов;
 * - среднюю стоимость одного заказа;
 * - долю заказов, которые были куплены в рассрочку;
 * - долю заказов, которые были куплены с использованием промокодов;
 * - долю пользователей, совершивших отмену заказа хотя бы один раз.
*/

SELECT 
	region,
	COUNT(user_id) AS count_users,
	SUM(total_orders) AS count_total_orders,
	ROUND(SUM(total_order_costs)::NUMERIC / SUM(total_orders), 1) AS avg_order_cost,
	ROUND(SUM(num_installment_orders)::NUMERIC / SUM(total_orders) * 100, 2) || '%' AS ratio_installments_orders, --добавил проценты
	ROUND(SUM(num_orders_with_promo)::NUMERIC / SUM(total_orders) * 100, 2) || '%' AS ratio_promo_orders,
	ROUND(AVG(used_cancel) * 100, 2) || '%' AS ratio_cancel_users 
FROM ds_ecom.product_user_features
GROUP BY region;

/* Краткий комментарий с выводами по результатам задачи 3.
 * Больше всего заказов и пользователей в Москве, хотя средний чек здесь меньше всего. 
 * В Москве рассрочкой пользовались немного меньше, чем в других регионах
 * В санкт-Петербурге пользовались промокодами чаще всего,
 * хотя процент пользователей с промокодами больше всего в Москве
 * 
*/



/* Задача 4. Активность пользователей по первому месяцу заказа в 2023 году
 * Разбейте пользователей на группы в зависимости от того, в какой месяц 2023 года они совершили первый заказ.
 * Для каждой группы посчитайте:
 * - общее количество клиентов, число заказов и среднюю стоимость одного заказа;
 * - средний рейтинг заказа;
 * - долю пользователей, использующих денежные переводы при оплате;
 * - среднюю продолжительность активности пользователя.
*/
set lc_time = 'ru_RU';
SELECT
	first_order_month,
	COUNT(user_id) AS count_users,
	SUM(s_total_orders) AS count_total_orders,
	ROUND(SUM(s_total_order_costs)::NUMERIC / SUM(s_total_orders), 1) AS avg_order_cost,
	ROUND(SUM(avg_rating_by_user * s_num_orders_with_rating)::NUMERIC / SUM(s_num_orders_with_rating), 2) AS avg_rating, --изменил, чтобы учитывались заказы с рейтингом
	ROUND(AVG(t_used_money_transfer) * 100, 2) || '%' AS ratio_users_with_money_transfer, --добавил проценты
	AVG(t_lifetime)::INTERVAL(0) AS avg_lifetime --добавил округление
FROM (
SELECT
	user_id,
	TO_CHAR(MIN(first_order_ts), 'TMmon') AS first_order_month, --добавил месяц как слово
	EXTRACT(MONTH FROM MIN(first_order_ts)) AS first_order_nu,
	SUM(total_orders) AS s_total_orders,
	SUM(num_orders_with_rating) AS s_num_orders_with_rating, --добавил подсчёт заказов с рейтингом
	SUM(total_order_costs) AS s_total_order_costs,
	SUM(avg_order_rating * total_orders) / SUM(total_orders)::REAL AS avg_rating_by_user,
	CASE
		WHEN SUM(used_money_transfer) > 0 THEN 1
		ELSE 0
	END AS t_used_money_transfer,
	MAX(last_order_ts) - MIN(first_order_ts) AS t_lifetime
FROM ds_ecom.product_user_features
GROUP BY user_id
HAVING EXTRACT(YEAR FROM MIN(first_order_ts)) = 2023) AS t 
GROUP BY first_order_month, first_order_nu 
ORDER BY first_order_nu;

/* Краткий комментарий с выводами по результатам задачи 4.
 * В первые месяцы года заметно меньше количесвта пользователей и заказов, в последние наоборот.
 * Можно выделить ноябрь на фоне остальных по количесвту пользователей и заказов
 * Самый высокий уровень стоимости чеков осенью
 * Средний рейтинг заказов заметно меньше в ноябре-декабре
 * Средняя продолжительность "жизни" клиентов падает с течением года
 */
