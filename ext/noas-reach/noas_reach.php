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
    $managedEntities = [
        "Individual",
        "Organization",
        "Household",
        "Contact",
    ];
    if (in_array($entity, $managedEntities)) {
        $paramsStr = $params == null ?
            "null" :
            join(", ", $params);
        $objectStr = print_r($objectRef, true);
        Civi::log()->info(
            <<<EOF
            [NoasReach] To do: Update full-text contents table
            [NoasReach] - Op: $action 
            [NoasReach] - Object name: $entity
            [NoasReach] - Object ID: $id
            [NoasReach] - Object ref: $objectStr
            [NoasReach] - Params: [$paramsStr]
            EOF
        );

        // To do: Update full-text contents table according to the operation
        // To do: Insertion ⇒ Insert content
        // To do: Update ⇒ Update content
        // To do: Deletion ⇒ Delete content
    } else {
        Civi::log()->info("Skipping unmanaged entity: $entity");
    }
}
