do $patch$declare s text;begin
 s=pg_get_functiondef('public.lumi_platform_state()'::regprocedure);
 if position('w.round_id=finished.id and w.user_id=u'in s)=0 then raise exception 'Winner selection source changed';end if;
 s=replace(s,'w.round_id=finished.id and w.user_id=u','w.user_id=u and w.created_at>clock_timestamp()-interval ''3 days'' order by w.created_at desc limit 1');
 execute s;
end;$patch$;
notify pgrst,'reload schema';
