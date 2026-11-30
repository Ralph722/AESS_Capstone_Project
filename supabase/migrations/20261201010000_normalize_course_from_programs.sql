-- Resolve course codes from public.programs (active + inactive) so eligibility
-- and linking stay in sync with admin-managed degree catalog.
-- STABLE (not IMMUTABLE) because the function reads table data.

create or replace function public.normalize_course(raw text)
returns text
language plpgsql
stable
set search_path = public
as $$
declare
  trimmed text := trim(coalesce(raw, ''));
  uppered text := upper(trimmed);
  cleaned text;
  matched text;
begin
  if trimmed = '' then
    return null;
  end if;

  -- Exact code match (case-insensitive), including inactive rows.
  select p.code into matched
  from public.programs p
  where upper(p.code) = uppered
  limit 1;
  if matched is not null then
    return matched;
  end if;

  -- Legacy BTLED spacing typos (only when that code still exists).
  if uppered in ('BTLED HE', 'BTLED- HE') then
    select p.code into matched from public.programs p where p.code = 'BTLED-HE' limit 1;
    if matched is not null then return matched; end if;
  elsif uppered = 'BTLED IA' then
    select p.code into matched from public.programs p where p.code = 'BTLED-IA' limit 1;
    if matched is not null then return matched; end if;
  elsif uppered = 'BTLED ICT' then
    select p.code into matched from public.programs p where p.code = 'BTLED-ICT' limit 1;
    if matched is not null then return matched; end if;
  end if;

  -- Full-name match: strip punctuation, collapse spaces, compare uppercase.
  cleaned := upper(regexp_replace(trimmed, '[^A-Za-z0-9]+', ' ', 'g'));
  cleaned := trim(regexp_replace(cleaned, '\s+', ' ', 'g'));

  select p.code into matched
  from public.programs p
  where trim(
          regexp_replace(
            upper(regexp_replace(p.name, '[^A-Za-z0-9]+', ' ', 'g')),
            '\s+',
            ' ',
            'g'
          )
        ) = cleaned
  limit 1;
  if matched is not null then
    return matched;
  end if;

  -- Short aliases that historically mapped to BSIT.
  if cleaned in (
    'BS INFORMATION TECHNOLOGY',
    'BACHELOR OF SCIENCE IN IT'
  ) then
    select p.code into matched from public.programs p where p.code = 'BSIT' limit 1;
    if matched is not null then return matched; end if;
  end if;

  return null;
end;
$$;

revoke all on function public.normalize_course(text) from public, anon;
grant execute on function public.normalize_course(text) to authenticated, anon, service_role;
