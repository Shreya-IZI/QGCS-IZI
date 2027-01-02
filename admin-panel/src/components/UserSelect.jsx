import React from "react";

export default function UserSelect({ users, value, onChange }) {
    return (
        <label className="select-wrap">
            <select aria-label="User" value={value} onChange={(e) => onChange(e.target.value)}>
                <option value="all">All users</option>
                {users.map((u) => <option key={u.id} value={u.id}>{`${u.username} (${u.email})`}</option>)}
            </select>
        </label>
    );
}
