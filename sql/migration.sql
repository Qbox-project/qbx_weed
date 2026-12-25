ALTER TABLE IF EXISTS `house_plants` RENAME TO `weed_plants`;

ALTER TABLE `weed_plants`
  DROP INDEX IF EXISTS `building`,
  CHANGE COLUMN IF EXISTS `building` `property` varchar(50) NULL,
  CHANGE COLUMN IF EXISTS `progress` `stageProgress` int NULL;

UPDATE `weed_plants` SET
  `stage` = CASE
    WHEN `stage` REGEXP '^stage-[a-z]$' THEN ORD(LOWER(RIGHT(`stage`, 1))) - ORD('a') + 1
    WHEN `stage` REGEXP '[1-9][0-9]*$' THEN REGEXP_SUBSTR(`stage`, '[1-9][0-9]*$')
    ELSE 1
  END,
  `sort` = CASE `sort`
    WHEN 'og-kush' THEN 'og_kush'
    WHEN 'purple-haze' THEN 'purple_haze'
    WHEN 'white-widow' THEN 'white_widow'
    ELSE `sort`
  END,
  `gender` = IF(`gender` IN ('female', 'woman'), 'female', 'male'),
  `food` = COALESCE(`food`, 100),
  `health` = COALESCE(`health`, 100),
  `stageProgress` = COALESCE(`stageProgress`, 0);

ALTER TABLE `weed_plants`
  MODIFY COLUMN `stage` tinyint NOT NULL DEFAULT 1,
  MODIFY COLUMN `gender` enum('male', 'female') NOT NULL,
  MODIFY COLUMN `stageProgress` tinyint NOT NULL DEFAULT 0;
