import React from "react";

/** Keeps the menu usable when one page fails. */
export default class ErrorBoundary extends React.Component {
    state = { failed: false };

    static getDerivedStateFromError() {
        return { failed: true };
    }

    render() {
        if (!this.state.failed) return this.props.children;
        return (
            <div className="card empty-state" role="alert">
                <p className="empty-title">This page stopped working</p>
                <p className="muted">Try again, or choose another page from the menu.</p>
                <button className="button button-primary button-sm" type="button" onClick={() => this.setState({ failed: false })}>Try again</button>
            </div>
        );
    }
}
