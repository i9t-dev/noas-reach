<?php
declare(strict_types = 1);

use CRM_NoasReach_ExtensionUtil as E;
use Civi\Api4\NrContent;
use Civi\Api4\Contact;
use Civi\Api4\Phone;
use Civi\Api4\Email;
use Civi\Api4\Address;

final class CRM_NoasReach_BAO_NrContent extends CRM_NoasReach_DAO_NrContent {

  /**
   * Rebuilds the full-text content for a core entity.
   *
   * @param string $type
   *   The core entity type (Contact, Membership, Contribution).
   * @param int $id
   *   The entity ID.
   */
  public static function updateForCoreEntity(string $type, int $id): void
  {
    if ($type === "Contact") {
      self::updateForContact($id);
    } else {
      Civi::log()->info("[NoasReach] TBD: Rebuild content for entity of type $type");
    }
  }

  /**
   * Rebuilds and stores the full-text content for a contact.
   *
   * @param int $contactId
   *   The contact ID.
   */
  private static function updateForContact(int $contactId): void
  {
    $contact = Contact::get(FALSE)
      ->addSelect('contact_type', 'display_name')
      ->addWhere('id', '=', $contactId)
      ->execute()
      ->first();

    if ($contact) {
      self::saveContactContent($contactId, $contact);
    }
  }

  /**
   * Builds and stores the full-text content for a contact.
   *
   * @param int $contactId
   *   The contact ID.
   * @param array $contact
   *   The contact record with at least contact_type and display_name.
   */
  private static function saveContactContent(int $contactId, array $contact): void
  {
    $phone = Phone::get(FALSE)
      ->addSelect('phone')
      ->addWhere('contact_id', '=', $contactId)
      ->addWhere('is_primary', '=', TRUE)
      ->execute()
      ->first();

    $email = Email::get(FALSE)
      ->addSelect('email')
      ->addWhere('contact_id', '=', $contactId)
      ->addWhere('is_primary', '=', TRUE)
      ->execute()
      ->first();

    $address = Address::get(FALSE)
      ->addSelect('street_address', 'city', 'country_id.name')
      ->addWhere('contact_id', '=', $contactId)
      ->addWhere('is_primary', '=', TRUE)
      ->execute()
      ->first();

    $content = self::buildContent($contact, $phone, $email, $address);

    NrContent::save(FALSE)
      ->addRecord([
        'entity_type' => 'Contact',
        'entity_id' => $contactId,
        'content' => $content,
      ])
      ->setMatch(['entity_type', 'entity_id'])
      ->execute();
  }

  /**
   * Builds the full-text content string from fetched contact data.
   *
   * Pure function: no I/O, no side effects.
   *
   * @param array $contact
   *   Contact record with contact_type and display_name.
   * @param array|null $phone
   *   Primary phone record, or null.
   * @param array|null $email
   *   Primary email record, or null.
   * @param array|null $address
   *   Primary address record, or null.
   *
   * @return string
   *   The newline-joined content.
   */
  private static function buildContent(
    array $contact,
    ?array $phone,
    ?array $email,
    ?array $address
  ): string {
    $lines = [
      $contact['contact_type'],
      $contact['display_name'],
    ];
    if ($phone) {
      $lines[] = $phone['phone'];
    }
    if ($email) {
      $lines[] = $email['email'];
    }
    if ($address) {
      $addressLines = array_filter([
        $address['street_address'] ?? NULL,
        $address['city'] ?? NULL,
        $address['country_id.name'] ?? NULL,
      ]);
      if (!empty($addressLines)) {
        $lines[] = implode("\n", $addressLines);
      }
    }

    return implode("\n", $lines);
  }
}
