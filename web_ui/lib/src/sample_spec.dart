/// The spec behind the "Load sample" button.
library;

/// Name used for the sample spec.
const sampleSpecName = 'pet_shop';

/// A small OpenAPI 3 spec: three operations on two paths, an enum and a
/// `oneOf` union with a discriminator.
const sampleSpecYaml = r'''openapi: 3.0.3
info:
  title: Pet shop
  description: A small sample spec for the swagger_dart_code_generator web page.
  version: 1.0.0
servers:
  - url: https://pet-shop.example.com/v1
paths:
  /pets:
    get:
      operationId: listPets
      summary: Lists the pets, optionally filtered by status
      parameters:
        - name: status
          in: query
          schema:
            $ref: '#/components/schemas/PetStatus'
        - name: limit
          in: query
          schema:
            type: integer
            format: int32
      responses:
        '200':
          description: The pets
          content:
            application/json:
              schema:
                type: array
                items:
                  $ref: '#/components/schemas/Pet'
    post:
      operationId: addPet
      summary: Adds a pet
      requestBody:
        required: true
        content:
          application/json:
            schema:
              $ref: '#/components/schemas/Pet'
      responses:
        '201':
          description: The added pet
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Pet'
  /pets/{petId}:
    get:
      operationId: getPet
      summary: Finds a pet by its id
      parameters:
        - name: petId
          in: path
          required: true
          schema:
            type: integer
            format: int64
      responses:
        '200':
          description: The pet
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Pet'
        '404':
          description: No pet with this id
components:
  schemas:
    PetStatus:
      type: string
      enum:
        - available
        - pending
        - sold
    Cat:
      type: object
      required:
        - kind
        - name
      properties:
        kind:
          type: string
        id:
          type: integer
          format: int64
        name:
          type: string
        status:
          $ref: '#/components/schemas/PetStatus'
        livesLeft:
          type: integer
    Dog:
      type: object
      required:
        - kind
        - name
      properties:
        kind:
          type: string
        id:
          type: integer
          format: int64
        name:
          type: string
        status:
          $ref: '#/components/schemas/PetStatus'
        isGoodBoy:
          type: boolean
    Pet:
      oneOf:
        - $ref: '#/components/schemas/Cat'
        - $ref: '#/components/schemas/Dog'
      discriminator:
        propertyName: kind
        mapping:
          cat: '#/components/schemas/Cat'
          dog: '#/components/schemas/Dog'
''';
