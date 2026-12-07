-- Calisthenics is a place, not a sport: plans can be for a calisthenics park (bars only).
alter table public.training_plans drop constraint if exists training_plans_location_check;
alter table public.training_plans
    add constraint training_plans_location_check check (location in ('gym', 'home', 'park', 'other'));
