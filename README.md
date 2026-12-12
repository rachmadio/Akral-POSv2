# Akral POS

Browser-based MVP for Akral Coffee Shop, built from `akral-pos-mvp-prd.md`.

## Start

Open `index.html` in a current browser. The app works without a build step.

## Included

- Cashier menu browsing, search, item notes, quantities, discounts, cash change, QRIS selection, order confirmation, and daily order IDs
- Menu and category management, including hide/show, soft delete, and optional image uploads
- Single menu items and bundles made from multiple single items
- Searchable order history with expandable details and CSV export
- Date-filtered sales dashboard, category revenue chart, menu counts, and searchable order log with multi-category filtering
- Tablet, desktop, and narrow-screen layouts with keyboard focus states

The starting menu is sample data. The app also includes clearly marked mock orders dated November 1 to 22, 2026. Replace the menu and remove the mock orders before using it for live sales.

## Storage limits

This build stores menu, orders, and uploaded images in the current browser's local storage. It does not include a server, authentication, multi-device sync, shared order IDs, or automated backups. Keep exported CSV copies until a shared database is connected. Orders cannot be confirmed while the browser reports that it is offline.
