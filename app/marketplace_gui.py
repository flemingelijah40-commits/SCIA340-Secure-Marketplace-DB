"""
SCIA 340 — Secure Online Marketplace Database Demonstration GUI (Tkinter)
Demonstrates:
  1. Switching active user context dynamically via SET LOCAL app.current_user_id
  2. Parameterized queries for untrusted inputs
  3. Strict allowlist mapping for ORDER BY columns and directions
  4. Real-time Row-Level Security (RLS) filtering on listings, orders, and payment tokens
  5. Safe error handling & sanitized audit logging
"""

import os
import uuid
import tkinter as tk
from tkinter import ttk, messagebox
import psycopg
from psycopg import sql
from psycopg.rows import dict_row
from pathlib import Path
from dotenv import load_dotenv

ENV_PATH = Path(__file__).resolve().parent.parent / ".env"
load_dotenv(dotenv_path=ENV_PATH, override=True)

ALLOWED_SORT_COLUMNS = {
    "price": sql.Identifier("price"),
    "created_at": sql.Identifier("created_at"),
    "title": sql.Identifier("title"),
}

ALLOWED_SORT_DIRECTIONS = {
    "asc": sql.SQL("ASC"),
    "desc": sql.SQL("DESC"),
}

DEMO_USERS = {
    "Alice (Buyer - 1000...0001)": "10000000-0000-0000-0000-000000000001",
    "Bob (Seller - 2000...0002)": "20000000-0000-0000-0000-000000000002",
    "Carol (Seller - 2000...0001)": "20000000-0000-0000-0000-000000000001",
    "Dave (Seller - 2000...0002)": "20000000-0000-0000-0000-000000000002",
    "Erin (Support - 3000...0001)": "30000000-0000-0000-0000-000000000001",
    "Frank (Support - 3000...0002)": "30000000-0000-0000-0000-000000000002",
}


class MarketplaceApp(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("SCIA 340 — Secure Marketplace RLS Demonstrator")
        self.geometry("960x680")
        self.configure(padx=14, pady=14)

        self._build_ui()
        self.refresh_all_views()

    # -------------------------------------------------------------------------
    # Database Security Helpers
    # -------------------------------------------------------------------------
    def _get_connection(self) -> psycopg.Connection:
        return psycopg.connect(
            host=os.environ.get("DB_HOST", "localhost"),
            port=os.environ.get("DB_PORT", "5432"),
            dbname=os.environ.get("DB_NAME", "marketplace_db"),
            user=os.environ.get("DB_USER", "app_user"),
            password=os.environ.get("DB_PASSWORD"),
            sslmode=os.environ.get("DB_SSLMODE", "prefer"),
            row_factory=dict_row,
        )

    def _active_user_id(self) -> str:
        selected_label = self.user_var.get()
        raw_id = DEMO_USERS[selected_label]
        return str(uuid.UUID(raw_id))

    def _set_rls_context(self, cur: psycopg.Cursor, user_id: str) -> None:
        cur.execute("SELECT set_config('app.current_user_id', %s, true);", (user_id,))

    # -------------------------------------------------------------------------
    # UI Layout
    # -------------------------------------------------------------------------
    def _build_ui(self) -> None:
        # Top Identity & Filter Bar
        top_frame = ttk.LabelFrame(self, text="1. Active Session Identity & Query Controls", padding=10)
        top_frame.pack(fill="x", pady=(0, 10))

        ttk.Label(top_frame, text="Active User:").grid(row=0, column=0, sticky="w", padx=(0, 6))
        self.user_var = tk.StringVar(value=list(DEMO_USERS.keys())[0])
        user_combo = ttk.Combobox(
            top_frame, textvariable=self.user_var, values=list(DEMO_USERS.keys()), state="readonly", width=30
        )
        user_combo.grid(row=0, column=1, padx=(0, 14))
        user_combo.bind("<<ComboboxSelected>>", lambda _e: self.refresh_all_views())

        ttk.Label(top_frame, text="Search Title:").grid(row=0, column=2, sticky="w", padx=(0, 6))
        self.search_var = tk.StringVar()
        ttk.Entry(top_frame, textvariable=self.search_var, width=20).grid(row=0, column=3, padx=(0, 14))

        ttk.Label(top_frame, text="Sort By:").grid(row=0, column=4, sticky="w", padx=(0, 6))
        self.sort_col_var = tk.StringVar(value="price")
        # Editable combobox lets you type a SQL injection payload during your live demo
        ttk.Combobox(
            top_frame, textvariable=self.sort_col_var, values=["price", "title", "created_at"], width=14
        ).grid(row=0, column=5, padx=(0, 8))

        self.sort_dir_var = tk.StringVar(value="asc")
        ttk.Combobox(
            top_frame, textvariable=self.sort_dir_var, values=["asc", "desc"], state="readonly", width=6
        ).grid(row=0, column=6, padx=(0, 10))

        ttk.Button(top_frame, text="Refresh Views", command=self.refresh_all_views).grid(row=0, column=7)

        # Middle Notebook Tabs (Listings / Orders & Tokens / Support Cases)
        notebook = ttk.Notebook(self)
        notebook.pack(fill="both", expand=True, pady=(0, 10))

        # Tab 1: Listings
        listings_tab = ttk.Frame(notebook, padding=8)
        notebook.add(listings_tab, text="Marketplace Listings (RLS Scoped)")
        self.listings_tree = self._create_tree(
            listings_tab, ("listing_id", "title", "price", "stock_quantity", "is_active")
        )

        # Tab 2: Orders & Payment Tokens
        orders_tab = ttk.Frame(notebook, padding=8)
        notebook.add(orders_tab, text="Orders & Payment Tokens (RLS Scoped)")
        self.orders_tree = self._create_tree(
            orders_tab, ("order_id", "status", "total_amount", "synthetic_token", "payment_status")
        )

        # Tab 3: Support Cases
        cases_tab = ttk.Frame(notebook, padding=8)
        notebook.add(cases_tab, text="Support Disputes (RLS Scoped)")
        self.cases_tree = self._create_tree(
            cases_tab, ("case_id", "order_id", "status", "issue_description")
        )

        # Bottom Security Action Bar (Test Cross-Seller Price Update)
        action_frame = ttk.LabelFrame(
            self, text="2. Security Test Action — Update Selected Listing Price (Tests RLS WITH CHECK)", padding=10
        )
        action_frame.pack(fill="x", pady=(0, 8))

        ttk.Label(action_frame, text="New Price ($):").pack(side="left", padx=(0, 6))
        self.price_var = tk.StringVar(value="0.01")
        ttk.Entry(action_frame, textvariable=self.price_var, width=12).pack(side="left", padx=(0, 10))
        ttk.Button(
            action_frame, text="Attempt Price Update on Selected Row", command=self.attempt_price_update
        ).pack(side="left")

        # Status / Security Event Log Banner
        self.status_var = tk.StringVar(value="Ready.")
        status_label = ttk.Label(self, textvariable=self.status_var, relief="sunken", padding=6)
        status_label.pack(fill="x")

    def _create_tree(self, parent: ttk.Frame, columns: tuple[str, ...]) -> ttk.Treeview:
        tree = ttk.Treeview(parent, columns=columns, show="headings", height=10)
        for col in columns:
            tree.heading(col, text=col.replace("_", " ").title())
            tree.column(col, width=170, anchor="w")
        tree.pack(fill="both", expand=True)
        return tree

    # -------------------------------------------------------------------------
    # Database Queries & Security Demonstrations
    # -------------------------------------------------------------------------
    def refresh_all_views(self) -> None:
        user_id = self._active_user_id()

        col_ident = ALLOWED_SORT_COLUMNS.get(self.sort_col_var.get().strip().lower())
        dir_sql = ALLOWED_SORT_DIRECTIONS.get(self.sort_dir_var.get().strip().lower())

        if col_ident is None or dir_sql is None:
            self.status_var.set("BLOCKED BY ALLOWLIST: Invalid sort column or direction rejected before SQL execution.")
            messagebox.showwarning(
                "Input Validation Blocked",
                "Invalid sort column or direction.\nDynamic identifiers must match the server allowlist.",
            )
            return

        listings_query = sql.SQL(
            """
            SELECT listing_id, title, price, stock_quantity, is_active
            FROM listings
            WHERE title ILIKE %s
            ORDER BY {sort_col} {sort_dir};
            """
        ).format(sort_col=col_ident, sort_dir=dir_sql)

        try:
            with self._get_connection() as conn:
                with conn.transaction():
                    with conn.cursor() as cur:
                        self._set_rls_context(cur, user_id)

                        # 1. Fetch Listings
                        cur.execute(listings_query, (f"%{self.search_var.get()}%",))
                        self._populate_tree(self.listings_tree, cur.fetchall())

                        # 2. Fetch Orders + Synthetic Payment Tokens
                        cur.execute(
                            """
                            SELECT o.order_id, o.status, o.total_amount, p.synthetic_token, p.status AS payment_status
                            FROM orders o
                            LEFT JOIN payment_tokens p ON p.order_id = o.order_id
                            ORDER BY o.created_at DESC;
                            """
                        )
                        self._populate_tree(self.orders_tree, cur.fetchall())

                        # 3. Fetch Support Cases
                        cur.execute(
                            """
                            SELECT case_id, order_id, status, issue_description
                            FROM support_cases
                            ORDER BY created_at DESC;
                            """
                        )
                        self._populate_tree(self.cases_tree, cur.fetchall())

            self.status_var.set(f"Loaded RLS-filtered views for {self.user_var.get()}")
        except psycopg.Error:
            self.status_var.set("Database error: Operation rejected by policy or connection settings.")
            messagebox.showerror("Database Error", "Unable to retrieve records due to a security or connection policy.")

    def _populate_tree(self, tree: ttk.Treeview, rows: list[dict]) -> None:
        tree.delete(*tree.get_children())
        for row in rows:
            tree.insert("", "end", values=list(row.values()))

    def attempt_price_update(self) -> None:
        selected = self.listings_tree.selection()
        if not selected:
            messagebox.showinfo("Select a Listing", "Click a listing row in the table first.")
            return

        listing_id = str(uuid.UUID(str(self.listings_tree.item(selected[0])["values"][0])))
        user_id = self._active_user_id()

        try:
            new_price = float(self.price_var.get())
        except ValueError:
            messagebox.showwarning("Invalid Price", "Enter a valid numeric price.")
            return

        try:
            with self._get_connection() as conn:
                with conn.transaction():
                    with conn.cursor() as cur:
                        self._set_rls_context(cur, user_id)
                        cur.execute(
                            "UPDATE listings SET price = %s WHERE listing_id = %s;",
                            (new_price, listing_id),
                        )
                        affected = cur.rowcount

                        cur.execute(
                            """
                            INSERT INTO audit_events (app_user_id, action_type, table_name, record_id, query_text)
                            VALUES (%s, %s, %s, %s, %s);
                            """,
                            (
                                user_id,
                                "UPDATE" if affected == 1 else "DENIED_UPDATE",
                                "listings",
                                listing_id,
                                "UPDATE listings SET price = $1 WHERE listing_id = $2",
                            ),
                        )

            self.refresh_all_views()
            if affected == 1:
                self.status_var.set(f"AUTHORIZED: Updated listing {listing_id} to ${new_price:.2f} (1 row affected).")
            else:
                self.status_var.set(f"DENIED BY RLS: 0 rows updated. {self.user_var.get()} does not own this listing.")
                messagebox.showwarning(
                    "Blocked by Row-Level Security",
                    "0 rows updated.\nPostgreSQL RLS prevented modifying another user's listing.",
                )
        except psycopg.Error:
            self.status_var.set("DENIED BY CONSTRAINT/POLICY: Update rejected by database.")
            messagebox.showerror("Database Policy Rejection", "The database rejected this update (e.g., negative price CHECK constraint).")


if __name__ == "__main__":
    app = MarketplaceApp()
    app.mainloop()