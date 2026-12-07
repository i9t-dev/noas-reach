<?php declare(strict_types=1);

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

/**
 * Maps a triggered entity type to its core entity type.
 *
 * Core entities are the types inserted by auto-install.sql:
 * Contact, Membership, Contribution.
 *
 * @param string $entity
 *   The entity type that triggered the hook.
 *
 * @return string|null
 *   The matching core entity type, or null if the entity is not managed.
 */
function _noas_reach_coreEntityFor(string $entity): ?string
{
    $hookEntityToCore = [
        'Contact' => 'Contact',
        'Individual' => 'Contact',
        'Organization' => 'Contact',
        'Household' => 'Contact',
        'Membership' => 'Membership',
        'Contribution' => 'Contribution',
    ];
    $coreEntities = ['Contact', 'Membership', 'Contribution'];
    $coreEntity = $hookEntityToCore[$entity] ?? null;
    if ($coreEntity !== null && in_array($coreEntity, $coreEntities, true)) {
        return $coreEntity;
    }
    return null;
}

function noas_reach_civicrm_post(
    string $action,
    string $entity,
    int $id,
    mixed &$objectRef = NULL,
    ?array $params = NULL
): void {
    // Requirements:
    // - [x] The hook considers as core entities the types of entities inserted by auto-install.sql
    // - [x] If the entity that triggered the hook matches a core entity, the hook collects that core entity
    // - [x] It rebuilds the content entities matching the collected contact entities
    // - [x] It rebuilds the content entities matching the collected non-contact core entities
    // - If the trigger entity corresponds to a non-core entity, the hook collects the core entities that directly point to the trigger entity
    // - The hook transitively collects the references to core entities
    // - The hook only collects references from non-core entities
    $collected = [];
    $coreEntity = _noas_reach_coreEntityFor($entity);
    if ($coreEntity !== null) {
        $collected[] = ['entity_type' => $coreEntity, 'entity_id' => $id];
    }

    if (!empty($collected)) {
        $paramsStr = $params == null
            ? 'null'
            : implode(
                separator: ', ',
                array: array_map(
                    fn($p) => print_r(value: $p, return: true),
                    $params
                ),
            );
        $objectStr = print_r($objectRef, true);
        $collectedStr = join(', ', array_map(
            fn($entry) => "{$entry['entity_type']}#{$entry['entity_id']}",
            $collected
        ));
        Civi::log()->info(
            <<<EOF
            [NoasReach] Update full-text contents table
            [NoasReach] - Op: $action
            [NoasReach] - Object name: $entity
            [NoasReach] - Object ID: $id
            [NoasReach] - Object ref: $objectStr
            [NoasReach] - Params: [$paramsStr]
            [NoasReach] - Collected core entities: [$collectedStr]
            EOF
        );

        if ($action === 'edit') {
            foreach ($collected as ['entity_type' => $coreType, 'entity_id' => $coreId]) {
                CRM_NoasReach_BAO_NrContent::updateForCoreEntity($coreType, $coreId);
            }
        }
        // To do: Insertion ⇒ Insert content
        // To do: Deletion ⇒ Delete content
    } else {
        Civi::log()->info("Skipping unmanaged entity: $entity");
    }
}
