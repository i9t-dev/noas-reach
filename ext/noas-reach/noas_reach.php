<?php

declare(strict_types=1);

// phpcs:disable PSR1.Files.SideEffects
require_once 'noas_reach.civix.php';
// phpcs:enable

use CRM_NoasReach_ExtensionUtil as E;

/**
 * Implements hook_civicrm_config().
 *
 * @link https://docs.civicrm.org/dev/en/latest/hooks/hook_civicrm_config/
 */
function noas_reach_civicrm_config(\CRM_Core_Config $config): void
{
    _noas_reach_civix_civicrm_config($config);
}

/**
 * Implements hook_civicrm_install().
 *
 * @link https://docs.civicrm.org/dev/en/latest/hooks/hook_civicrm_install
 */
function noas_reach_civicrm_install(): void
{
    _noas_reach_civix_civicrm_install();
    CRM_NoasReach_DatabaseSetup::install();
}

/**
 * Implements hook_civicrm_enable().
 *
 * @link https://docs.civicrm.org/dev/en/latest/hooks/hook_civicrm_enable
 */
function noas_reach_civicrm_enable(): void
{
    _noas_reach_civix_civicrm_enable();
}

function noas_reach_civicrm_uninstall(): void
{
    CRM_NoasReach_DatabaseSetup::uninstall();
}

function noas_reach_civicrm_post(
    string $action,
    string $entity,
    int $id,
    mixed &$objectRef = NULL,
    ?array $params = NULL
): void {
    // Requirements:
    // - [x] The hook considers as core entities the types of entities inserted by auto-install.sql
    // - If a core entity triggered the hook, the hook collects that core entity
    // - Otherwise, the hook collects the core entities that the auto-install.sql script used to build the contents
    // - The hook transitively collects the references to core entities
    // - The hook only collects references from non-core entities
    // - It rebuilds the content entities matching these core entities
    $hookEntityToCore = [
        "Contact"      => "Contact",
        "Individual"   => "Contact",
        "Organization" => "Contact",
        "Household"    => "Contact",
        "Membership"   => "Membership",
        "Contribution" => "Contribution",
    ];
    $coreEntities = ["Contact", "Membership", "Contribution"];
    $coreEntity = $hookEntityToCore[$entity] ?? null;
    if ($coreEntity !== null && in_array($coreEntity, $coreEntities)) {
        $paramsStr = $params == null ?
            "null" :
            join(", ", $params);
        $objectStr = print_r($objectRef, true);
        Civi::log()->info(
            <<<EOF
            [NoasReach] Update full-text contents table
            [NoasReach] - Op: $action
            [NoasReach] - Object name: $entity
            [NoasReach] - Object ID: $id
            [NoasReach] - Object ref: $objectStr
            [NoasReach] - Params: [$paramsStr]
            EOF
        );

        if ($action === "edit") {
            CRM_NoasReach_BAO_NrContent::updateForCoreEntity($coreEntity, $id);
        }
        // To do: Insertion ⇒ Insert content
        // To do: Deletion ⇒ Delete content
    } else {
        Civi::log()->info("Skipping unmanaged entity: $entity");
    }
}
