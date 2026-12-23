-- Preserve existing deadlines. Only new trials get the new duration.
CREATE OR REPLACE FUNCTION private.gaptrack_apply_free_trial()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  trial_duration CONSTANT interval := interval '14 days';
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.subscription_plan = 'free' THEN
      IF NEW.free_expires_at IS NULL THEN
        NEW.free_expires_at := pg_catalog.now() + trial_duration;
      END IF;
    ELSE
      NEW.free_expires_at := NULL;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.subscription_plan IN ('premium_solo', 'premium_team') THEN
    NEW.free_expires_at := NULL;
  ELSIF OLD.subscription_plan IS DISTINCT FROM 'free'
        AND NEW.subscription_plan = 'free' THEN
    NEW.free_expires_at := pg_catalog.now() + trial_duration;
  END IF;
  RETURN NEW;
END;
$function$;
