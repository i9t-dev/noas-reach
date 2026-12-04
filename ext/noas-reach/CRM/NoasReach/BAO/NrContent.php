<?php declare(strict_types=1);

use Civi\Api4\Address;
use Civi\Api4\Contact;
use Civi\Api4\Contribution;
use Civi\Api4\Email;
use Civi\Api4\Membership;
use Civi\Api4\NrContent;
use Civi\Api4\Phone;

final class CRM_NoasReach_BAO_NrContent extends CRM_NoasReach_DAO_NrContent
{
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
    if ($type === 'Contact') {
      self::updateForContact($id);
    } elseif ($type === 'Membership') {
      self::updateForMembership($id);
    } elseif ($type === 'Contribution') {
      self::updateForContribution($id);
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

    $content = self::buildContactContent($contact, $phone, $email, $address);

    self::saveContent('Contact', $contactId, $content);
  }

  /**
   * Rebuilds and stores the full-text content for a membership.
   *
   * @param int $membershipId
   *   The membership ID.
   */
  private static function updateForMembership(int $membershipId): void
  {
    $membership = Membership::get(FALSE)
      ->addSelect(
        'membership_type_id.name',
        'start_date',
        'end_date',
        'source',
        'status_id.label'
      )
      ->addWhere('id', '=', $membershipId)
      ->execute()
      ->first();

    if ($membership) {
      $content = self::buildMembershipContent($membership);
      self::saveContent('Membership', $membershipId, $content);
    }
  }

  /**
   * Rebuilds and stores the full-text content for a contribution.
   *
   * @param int $contributionId
   *   The contribution ID.
   */
  private static function updateForContribution(int $contributionId): void
  {
    $contribution = Contribution::get(FALSE)
      ->addSelect(
        'total_amount',
        'trxn_id',
        'receive_date',
        'payment_instrument_id.name'
      )
      ->addWhere('id', '=', $contributionId)
      ->execute()
      ->first();

    if ($contribution) {
      $content = self::buildContributionContent($contribution);
      self::saveContent('Contribution', $contributionId, $content);
    }
  }

  /**
   * Stores the full-text content for a core entity.
   *
   * @param string $entityType
   *   The core entity type (Contact, Membership, Contribution).
   * @param int $entityId
   *   The entity ID.
   * @param string $content
   *   The newline-joined content.
   */
  private static function saveContent(string $entityType, int $entityId, string $content): void
  {
    NrContent::save(FALSE)
      ->addRecord([
        'entity_type' => $entityType,
        'entity_id' => $entityId,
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
  private static function buildContactContent(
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

  /**
   * Build the content corresponding to a membership
   * @param array<string,string> $membership The membership
   */
  private static function buildMembershipContent(array $membership): string
  {
    $lines = array_filter([
      $membership['membership_type_id.name'] ?? NULL,
      $membership['start_date'] ?? NULL,
      $membership['end_date'] ?? NULL,
      $membership['source'] ?? NULL,
      $membership['status_id.label'] ?? NULL,
    ]);
    $content = implode("\n", $lines);
    return $content;
  }

  /**
   * Build the content corresponding to a contribution
   * @param array<string,string> $contribution The contribution
   */
  private static function buildContributionContent(array $contribution): string
  {
    $lines = array_filter([
      $contribution['total_amount'] ?? NULL,
      $contribution['trxn_id'] ?? NULL,
      isset($contribution['receive_date'])
        ? date('Y-m-d', strtotime($contribution['receive_date']))
        : NULL,
      $contribution['payment_instrument_id.name'] ?? NULL,
    ]);
    $content = implode("\n", $lines);
    return $content;
  }
}
