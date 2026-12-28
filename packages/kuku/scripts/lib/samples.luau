-- Offline design fixtures only. No verified coordinates or assets.
return {
    faction = {
        schemaVersion = 1,
        id = "custom_harbor",
        revision = 1,
        name = "Harbor Crew",
        color = "#337A86",
        models = {
            {
                model = "a_m_y_skater_01",
                weight = 3,
                defaultLookId = "default",
                looks = {{id = "default", kind = "model_default", weight = 1}}
            }
        }
    },
    area = {
        schemaVersion = 1,
        id = "custom_harbor_courtyard",
        revision = 1,
        name = "Harbor Courtyard",
        factionId = "custom_harbor",
        boundary = {type = "circle", center = {120, -440, 14}, radius = 25, minZ = 10, maxZ = 20},
        population = {
            target = 6,
            max = 9,
            activationDistance = 90,
            deactivationDistance = 120,
            deactivationDelaySeconds = 10,
            modelPool = "inherit_faction"
        },
        spawnAnchors = {
            {
                id = "courtyard_entry",
                position = {118, -438, 14},
                headingRadians = 0,
                radius = 2,
                capacity = 3,
                weight = 1,
                groundPolicy = "probe"
            },
            {
                id = "courtyard_west",
                position = {108, -444, 14},
                headingRadians = 1.57,
                radius = 3,
                capacity = 3,
                weight = 1,
                groundPolicy = "probe"
            }
        },
        roaming = {mode = "bounded_wander", radius = 15, pauseSeconds = {3, 12}},
        activitySpots = {
            {
                id = "conversation_corner",
                type = "conversation",
                position = {125, -440, 14},
                capacity = 2,
                durationSeconds = {15, 45},
                weight = 2,
                requiresPartner = true,
                fallback = "skip"
            }
        }
    },
    patch = {
        schemaVersion = 1,
        npcPresets = {
            {
                id = "harbor_regular_look",
                revision = 1,
                name = "Harbor Regular Look",
                model = "a_m_y_skater_01",
                lookId = "default"
            }
        },
        aiTypes = {
            {
                id = "regular_profile",
                revision = 1,
                name = "Regular Profile",
                behaviorProfileId = "vanilla_default"
            }
        },
        factionPatch = {
            id = "custom_harbor",
            expectedRevision = 1,
            memberTypes = {
                {
                    id = "harbor_regular",
                    name = "Harbor Regular",
                    npcPresetId = "harbor_regular_look",
                    aiTypeId = "regular_profile"
                }
            }
        },
        territoryPatch = {
            id = "custom_harbor_courtyard",
            expectedRevision = 1,
            composition = {{memberTypeId = "harbor_regular", count = 6}}
        }
    },
    conflict = {
        id = "standard",
        revision = 1,
        name = "Standard",
        enabled = true,
        allowOwnershipChange = false,
        offscreenEnabled = true,
        durationSeconds = {180, 480},
        offscreenIntervalSeconds = 5,
        maxConcurrentPerTerritory = 1,
        pauseInMenus = true,
        advanceWhileGameClosed = false
    },
    event = {
        id = "routine_activity",
        revision = 1,
        parameters = {"factionId", "territoryId", "spotId"},
        components = {
            {id = "validate", type = "eligibility", revision = 1},
            {id = "reserve", type = "participant_reservation", revision = 1},
            {id = "activity", type = "timed_activity", revision = 1},
            {id = "finish", type = "completion", revision = 1}
        },
        sequence = {"validate", "reserve", "activity", "finish"},
        allowOffscreen = true,
        interruptionPolicy = "suspend_then_revalidate"
    },
    policy = {
        schemaVersion = 1,
        id = "balanced_faction",
        revision = 1,
        name = "Balanced Faction",
        evaluationIntervalSeconds = {15, 25},
        maxCandidates = 12,
        selection = {mode = "weighted_shortlist", scoreMargin = 0.1, minimumScore = 0.35},
        commitment = {
            minimumSeconds = 30,
            switchMargin = 0.12,
            retryBackoffSeconds = 10,
            cooldownSeconds = 20
        },
        variation = {enabled = true, seedPolicy = "persist_per_faction"},
        decisionTypes = {
            {
                id = "routine_activity",
                considerations = {
                    {input = "scheduleFit", curve = "linear", weight = 2, fallback = 0.5},
                    {input = "spotAvailability", curve = "linear", weight = 1, unknown = "defer"}
                },
                eventDefinitionId = "routine_activity",
                eventDefinitionRevision = 1,
                requestTtlSeconds = 10
            }
        }
    }
}
