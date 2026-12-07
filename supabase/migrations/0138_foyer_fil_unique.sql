-- Foyer : un seul fil public, sans filtrage par communautÃ© suivie (demande du propriÃ©taire).
-- Les contrÃ´les de visibilitÃ©, de blocage et de modÃ©ration restent dans post_query/post_visible.
create or replace function community_feed(
  p_community uuid default null,
  p_before timestamptz default null,
  p_limit int default 20
)
returns table (
  post_id uuid, community_id uuid, community_name text, author_id uuid, author_name text, author_verified boolean,
  kind post_kind, body text, comments_enabled boolean, created_at timestamptz, edited boolean,
  reaction_count int, comment_count int, reacted boolean, saved boolean, is_mine boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_me profiles := community_guard(false);
begin
  return query select * from post_query(v_me.id, null, p_community, false, false, p_before, p_limit);
end;
$$;
