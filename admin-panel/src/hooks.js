import { useCallback, useEffect, useRef, useState } from "react";
import { apiRequest } from "./api";

/** Loads a path and keeps only the newest answer. Clears the data when loading fails. */
export function useData(path, token) {
    const [state, setState] = useState({ data: null, error: "", loading: true });
    const latest = useRef(0);

    const reload = useCallback(async () => {
        latest.current += 1;
        const request = latest.current;
        setState((previous) => ({ ...previous, loading: true }));
        try {
            const data = await apiRequest(path, token);
            if (request === latest.current) setState({ data, error: "", loading: false });
        } catch (err) {
            if (request === latest.current) setState({ data: null, error: err.message, loading: false });
        }
    }, [path, token]);

    useEffect(() => {
        reload();
        return () => { latest.current += 1; };
    }, [reload]);

    return { ...state, reload };
}

/** Follows a value once it has stopped changing, so that typing does not send a request per letter. */
export function useDebounced(value, delayMs = 300) {
    const [settled, setSettled] = useState(value);
    useEffect(() => {
        const timer = setTimeout(() => setSettled(value), delayMs);
        return () => clearTimeout(timer);
    }, [value, delayMs]);
    return settled;
}
