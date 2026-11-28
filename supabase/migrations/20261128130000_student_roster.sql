create table ednexus.academic_years (
    school_id uuid not null references ednexus.schools(id),
    id uuid not null default gen_random_uuid(),
    name text not null check (length(trim(name)) > 0),
    starts_on date not null,
    ends_on date not null check (ends_on >= starts_on),
    is_active boolean not null default false,
    primary key (school_id, id),
    unique (school_id, name)
);

create unique index academic_years_one_active_per_school
    on ednexus.academic_years (school_id) where is_active;

create table ednexus.sections (
    school_id uuid not null,
    academic_year_id uuid not null,
    id uuid not null default gen_random_uuid(),
    grade text not null check (length(trim(grade)) > 0),
    name text not null check (length(trim(name)) > 0),
    primary key (school_id, academic_year_id, id),
    unique (school_id, academic_year_id, grade, name),
    foreign key (school_id, academic_year_id)
        references ednexus.academic_years (school_id, id)
);

create table ednexus.students (
    school_id uuid not null references ednexus.schools(id),
    id uuid not null default gen_random_uuid(),
    admission_number text not null check (admission_number <> '' and admission_number = trim(admission_number)),
    display_name text not null check (length(trim(display_name)) > 0),
    primary key (school_id, id),
    unique (school_id, admission_number)
);

create table ednexus.enrollments (
    school_id uuid not null,
    id uuid not null default gen_random_uuid(),
    student_id uuid not null,
    academic_year_id uuid not null,
    section_id uuid not null,
    starts_on date not null,
    ends_on date check (ends_on >= starts_on),
    primary key (school_id, id),
    foreign key (school_id, student_id) references ednexus.students (school_id, id),
    foreign key (school_id, academic_year_id, section_id)
        references ednexus.sections (school_id, academic_year_id, id)
);

create unique index enrollments_one_current_per_year
    on ednexus.enrollments (school_id, student_id, academic_year_id) where ends_on is null;

create index enrollments_by_section
    on ednexus.enrollments (school_id, academic_year_id, section_id);

create table ednexus.guardian_student_links (
    school_id uuid not null,
    student_id uuid not null,
    guardian_user_id uuid not null,
    membership_role text generated always as ('guardian'::text) stored,
    linked_at timestamptz not null default now(),
    primary key (school_id, student_id, guardian_user_id),
    foreign key (school_id, student_id) references ednexus.students (school_id, id),
    foreign key (school_id, guardian_user_id, membership_role)
        references ednexus.school_memberships (school_id, user_id, role) on delete cascade
);

create index guardian_links_by_user
    on ednexus.guardian_student_links (guardian_user_id, school_id);

create function ednexus.can_read_school_roster(target_school_id uuid)
returns boolean
language sql stable security invoker set search_path = ''
as $$
    select exists (
        select 1
        from ednexus.school_memberships membership
        where membership.school_id = target_school_id
          and membership.user_id = (select auth.uid())
          and membership.role in ('school_admin', 'principal')
    );
$$;

revoke all on function ednexus.can_read_school_roster(uuid) from public, anon;
grant execute on function ednexus.can_read_school_roster(uuid) to authenticated;

alter table ednexus.academic_years enable row level security;
alter table ednexus.sections enable row level security;
alter table ednexus.students enable row level security;
alter table ednexus.enrollments enable row level security;
alter table ednexus.guardian_student_links enable row level security;

grant select on ednexus.academic_years, ednexus.sections, ednexus.students,
    ednexus.enrollments, ednexus.guardian_student_links to authenticated;

create policy read_school_years on ednexus.academic_years for select to authenticated
    using (ednexus.can_read_school_roster(school_id));

create policy read_school_sections on ednexus.sections for select to authenticated
    using (ednexus.can_read_school_roster(school_id));

create policy read_guardian_links on ednexus.guardian_student_links for select to authenticated
    using (ednexus.can_read_school_roster(school_id) or guardian_user_id = (select auth.uid()));

create policy read_roster_students on ednexus.students for select to authenticated
    using (
        ednexus.can_read_school_roster(school_id)
        or exists (
            select 1 from ednexus.guardian_student_links link
            where link.school_id = students.school_id and link.student_id = students.id
              and link.guardian_user_id = (select auth.uid())
        )
    );

create policy read_roster_enrollments on ednexus.enrollments for select to authenticated
    using (
        ednexus.can_read_school_roster(school_id)
        or exists (
            select 1 from ednexus.guardian_student_links link
            where link.school_id = enrollments.school_id and link.student_id = enrollments.student_id
              and link.guardian_user_id = (select auth.uid())
        )
    );
