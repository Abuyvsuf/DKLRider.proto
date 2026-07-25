# DKLRider App Prototype

A Flutter prototype for Dr Kalebi Labs to manage rider cash advances and reimbursements for sample-delivery trips.

## Implemented prototype scope

- Role-based login for rider, petty cash handler, and admin demo accounts.
- Pending rider signup and admin approval/disable workflow.
- Rider trip creation with geolocation capture and manual fallback.
- Cash advance and reimbursement requests with notes and photo attachment paths.
- Petty cash pending queue with approve/pay and reject actions.
- Mock `MpesaService` that simulates an STK push delay and returns a fake M-Pesa reference.
- In-app notifications for submitted, rejected, and paid requests.
- Admin reporting summary and CSV export text for request data.

## Demo accounts

- `admin@dkl.test`
- `cash@dkl.test`
- `rider@dkl.test`

## Notes

This repository contains the Flutter source and dependency manifest, but the current execution environment does not include the Flutter SDK, so analysis/build commands cannot be run here.
