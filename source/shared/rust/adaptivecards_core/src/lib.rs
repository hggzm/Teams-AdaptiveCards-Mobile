// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

//! Deterministic core routines shared by the Adaptive Cards ObjectModel (C++) and its Swift port.
//!
//! The crate does no I/O and reads no clock or time zone. Callers reach it through the C ABI in
//! [`ffi`] (header `include/adaptivecards_core.h`); Rust callers can use [`datetime`] directly.

mod civil;
pub mod datetime;
pub mod ffi;
