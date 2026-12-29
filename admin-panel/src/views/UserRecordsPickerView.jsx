import React, { useState } from "react";
import { getAvatarTone, getInitials } from "../api";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import { useData, useDebounced } from "../hooks";
import { sectionLabel } from "../navigation";

const PAGE_SIZE = 25;

export default function UserRecordsPickerView({ token, section, description, onSelectUser }) {
    const [search, setSearch] = useState("");
    const [page, setPage] = useState(1);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/users?${query}`, token);
    const users = data?.users || [];
    const [countKey, one, many] = section === "missions" ? ["missionCount", "mission", "missions"] : ["flightLogCount", "flight log", "flight logs"];

    return (
        <div>
            <PageHeader section={section} title={sectionLabel(section)} description={description} onRefresh={reload} refreshing={loading} />
            <section className="users-panel card">
                <div className="filter-bar">
                    <input type="search" maxLength={100} aria-label="Search users" placeholder="Search by username or email" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                </div>
                <div className="pick-grid">
                    {users.map((user) => {
                        const count = user[countKey] ?? 0;
                        return (
                            <button key={user.id} className="pick-card" type="button" onClick={() => onSelectUser(user)}>
                                <span className={`avatar ${getAvatarTone(user.username)}`} aria-hidden="true">{getInitials(user.username)}</span>
                                <span className="user-meta">
                                    <span className="user-name">{user.username}</span>
                                    <span className="user-email">{user.email}</span>
                                </span>
                                <span className={`pick-count ${count === 0 ? "muted" : ""}`}>{`${count} ${count === 1 ? one : many}`}</span>
                            </button>
                        );
                    })}
                </div>
                <ListState loading={loading} error={error} isEmpty={users.length === 0} onRetry={reload} title="No users found" text="Try a different username or email." />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>
        </div>
    );
}
