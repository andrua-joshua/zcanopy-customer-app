/// Shared property constants used by filters, recommendation payloads and
/// onboarding templates. Keep these aligned with `PROPERTY_TYPES` and
/// `DEFAULT_WEIGHTS` in the property microservice.
library;

const List<String> zcanopyPropertyTypes = <String>[
  'Bungalow',
  'Townhouse',
  'Condominium',
  'Studio',
  'Single Room',
  'Double Room',
  'Self-contained',
  'Shop Unit',
  'Stall',
  'Mall',
  'Plaza',
  'Corporate Tower',
  'Storage',
  'Depot',
  'Plot of Land',
  'Farmland',
  'Acreage',
  'Mailo Land',
  'Hotel',
  'Guest House',
  'Safari Lodge',
  'Lodge',
  'Shops Below, Flats Above',
  'Apartment',
  'House',
  'Villa',
  'Land',
];

const Map<String, double> zcanopyDefaultWeights = <String, double>{
  'location': 0.25,
  'price': 0.24,
  'bedrooms': 0.15,
  'propertyType': 0.09,
  'bathrooms': 0.03,
  'size': 0.05,
  'amenities': 0.08,
  'textSearch': 0.06,
  'personalization': 0.05,
};
