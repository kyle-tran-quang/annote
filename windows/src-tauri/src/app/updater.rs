//! AREA: updater. Owner: feedback & updater agent.
//! Ported from `Sources/AnnoteCore/Update.swift` and `UpdateInstall.swift`.
//! The steps live in `library/settings.rs`. The network sits behind `services::Net`.

use serde::{Deserialize, Serialize};

/// Serialized as `{"type":"available","version":..,"page":..,"canInstall":..}`, the shape `windows/ui/src/library/frame/settingsTypes.ts` reads.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum UpdateState {
    #[default]
    Idle,
    Checking,
    UpToDate,
    Available {
        version: String,
        page: String,
        can_install: bool,
    },
    Preparing,
    Ready {
        version: String,
    },
    Restarting,
    /// The download or the install did not work. The old app is untouched. The page offers Download.
    InstallFailed {
        version: String,
        page: String,
    },
    Failed,
}
