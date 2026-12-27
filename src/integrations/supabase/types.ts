export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.1"
  }
  public: {
    Tables: {
      account_requests: {
        Row: {
          auth_user_id: string | null
          contract_generation_status: string
          contract_required: boolean
          contract_template_key: string | null
          created_at: string | null
          cv_url: string | null
          date_delivrance_piece: string | null
          date_naissance: string | null
          departement: string | null
          departement_geo_id: string | null
          district_id: string | null
          email: string
          genre: string | null
          id: string
          justification: string | null
          lieu_naissance: string | null
          motif_rejet: string | null
          nom: string | null
          nom_complet: string
          numero_piece_identite: string | null
          ocr_identity_data: NonNullable<Json>
          photo_url: string | null
          piece_identite_recto_url: string | null
          piece_identite_verso_url: string | null
          poste_souhaite: string | null
          prenoms: string | null
          recruteur_user_id: string | null
          region_id: string | null
          role_souhaite: string
          sous_prefecture_id: string | null
          statut: string | null
          telephone: string
          telephone_indicatif: string | null
          telephone_local: string | null
          traite_le: string | null
          traite_par: string | null
          type_piece_identite: string | null
          updated_at: string | null
          username: string | null
        }
        ComputedFields: never
        Insert: {
          auth_user_id?: string | null
          contract_generation_status?: string
          contract_required?: boolean
          contract_template_key?: string | null
          created_at?: string | null
          cv_url?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          departement?: string | null
          departement_geo_id?: string | null
          district_id?: string | null
          email: string
          genre?: string | null
          id?: string
          justification?: string | null
          lieu_naissance?: string | null
          motif_rejet?: string | null
          nom?: string | null
          nom_complet: string
          numero_piece_identite?: string | null
          ocr_identity_data?: NonNullable<Json>
          photo_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_verso_url?: string | null
          poste_souhaite?: string | null
          prenoms?: string | null
          recruteur_user_id?: string | null
          region_id?: string | null
          role_souhaite: string
          sous_prefecture_id?: string | null
          statut?: string | null
          telephone: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          traite_le?: string | null
          traite_par?: string | null
          type_piece_identite?: string | null
          updated_at?: string | null
          username?: string | null
        }
        Update: {
          auth_user_id?: string | null
          contract_generation_status?: string
          contract_required?: boolean
          contract_template_key?: string | null
          created_at?: string | null
          cv_url?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          departement?: string | null
          departement_geo_id?: string | null
          district_id?: string | null
          email?: string
          genre?: string | null
          id?: string
          justification?: string | null
          lieu_naissance?: string | null
          motif_rejet?: string | null
          nom?: string | null
          nom_complet?: string
          numero_piece_identite?: string | null
          ocr_identity_data?: NonNullable<Json>
          photo_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_verso_url?: string | null
          poste_souhaite?: string | null
          prenoms?: string | null
          recruteur_user_id?: string | null
          region_id?: string | null
          role_souhaite?: string
          sous_prefecture_id?: string | null
          statut?: string | null
          telephone?: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          traite_le?: string | null
          traite_par?: string | null
          type_piece_identite?: string | null
          updated_at?: string | null
          username?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "account_requests_departement_geo_id_fkey"
            columns: ["departement_geo_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_departement_geo_id_fkey"
            columns: ["departement_geo_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "account_requests_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      acquisition_lots: {
        Row: {
          acquisition_id: string | null
          client_id: string
          created_at: string | null
          created_by: string | null
          date_attribution: string | null
          id: string
          lot_id: string
          notes: string | null
          surface_ha: number | null
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          client_id: string
          created_at?: string | null
          created_by?: string | null
          date_attribution?: string | null
          id?: string
          lot_id: string
          notes?: string | null
          surface_ha?: number | null
        }
        Update: {
          acquisition_id?: string | null
          client_id?: string
          created_at?: string | null
          created_by?: string | null
          date_attribution?: string | null
          id?: string
          lot_id?: string
          notes?: string | null
          surface_ha?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "acquisition_lots_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "acquisition_lots_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "acquisition_lots_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "acquisition_lots_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "acquisition_lots_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: false
            referencedRelation: "lots_hectares"
            referencedColumns: ["id"]
          },
        ]
      }
      acquisitions: {
        Row: {
          client_id: string
          created_at: string
          created_by: string | null
          duree_paiement_mois: number
          echeancier: NonNullable<Json>
          famille_offre: string | null
          formule_code: string
          formule_nom: string
          gestion_type: string | null
          id: string
          lot_id: string | null
          mensualite_montant: number
          mensualite_par_ha: number
          metadata: NonNullable<Json>
          mode_paiement: string
          montant_pi_par_ha: number
          montant_pi_total: number
          montant_promo_applique: number
          montant_total_contrat: number
          montant_total_par_ha: number
          necessite_foncier_client: boolean
          notes: string | null
          offre_code: string
          offre_id: string
          offre_nom: string
          offre_snapshot: NonNullable<Json>
          parcelle_id: string | null
          promotion_id: string | null
          statut: string
          statut_technique: string
          superficie_ha: number
          updated_at: string
          validation_at: string | null
          validation_commentaire: string | null
          validation_demande_at: string | null
          validation_par: string | null
          validation_statut: string
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          created_by?: string | null
          duree_paiement_mois?: number
          echeancier?: NonNullable<Json>
          famille_offre?: string | null
          formule_code: string
          formule_nom: string
          gestion_type?: string | null
          id?: string
          lot_id?: string | null
          mensualite_montant?: number
          mensualite_par_ha?: number
          metadata?: NonNullable<Json>
          mode_paiement?: string
          montant_pi_par_ha?: number
          montant_pi_total?: number
          montant_promo_applique?: number
          montant_total_contrat?: number
          montant_total_par_ha?: number
          necessite_foncier_client?: boolean
          notes?: string | null
          offre_code: string
          offre_id: string
          offre_nom: string
          offre_snapshot?: NonNullable<Json>
          parcelle_id?: string | null
          promotion_id?: string | null
          statut?: string
          statut_technique?: string
          superficie_ha: number
          updated_at?: string
          validation_at?: string | null
          validation_commentaire?: string | null
          validation_demande_at?: string | null
          validation_par?: string | null
          validation_statut?: string
        }
        Update: {
          client_id?: string
          created_at?: string
          created_by?: string | null
          duree_paiement_mois?: number
          echeancier?: NonNullable<Json>
          famille_offre?: string | null
          formule_code?: string
          formule_nom?: string
          gestion_type?: string | null
          id?: string
          lot_id?: string | null
          mensualite_montant?: number
          mensualite_par_ha?: number
          metadata?: NonNullable<Json>
          mode_paiement?: string
          montant_pi_par_ha?: number
          montant_pi_total?: number
          montant_promo_applique?: number
          montant_total_contrat?: number
          montant_total_par_ha?: number
          necessite_foncier_client?: boolean
          notes?: string | null
          offre_code?: string
          offre_id?: string
          offre_nom?: string
          offre_snapshot?: NonNullable<Json>
          parcelle_id?: string | null
          promotion_id?: string | null
          statut?: string
          statut_technique?: string
          superficie_ha?: number
          updated_at?: string
          validation_at?: string | null
          validation_commentaire?: string | null
          validation_demande_at?: string | null
          validation_par?: string | null
          validation_statut?: string
        }
        Relationships: [
          {
            foreignKeyName: "client_acquisitions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisitions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_acquisitions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_acquisitions_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: false
            referencedRelation: "lots_hectares"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisitions_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisitions_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisitions_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisitions_promotion_id_fkey"
            columns: ["promotion_id"]
            isOneToOne: false
            referencedRelation: "promotions"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_imports: {
        Row: {
          created_at: string
          created_by: string
          error: string | null
          file_name: string
          file_type: string
          id: string
          parcelle_id: string | null
          parsed: Json | null
          size_bytes: number | null
          status: string
          storage_path: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string
          error?: string | null
          file_name: string
          file_type: string
          id?: string
          parcelle_id?: string | null
          parsed?: Json | null
          size_bytes?: number | null
          status?: string
          storage_path?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string
          error?: string | null
          file_name?: string
          file_type?: string
          id?: string
          parcelle_id?: string | null
          parsed?: Json | null
          size_bytes?: number | null
          status?: string
          storage_path?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "acremap_imports_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_integration_settings: {
        Row: {
          api_base_url: string
          api_key: string
          enabled: boolean
          id: string
          updated_at: string
          webhook_secret: string
        }
        ComputedFields: never
        Insert: {
          api_base_url?: string
          api_key?: string
          enabled?: boolean
          id?: string
          updated_at?: string
          webhook_secret?: string
        }
        Update: {
          api_base_url?: string
          api_key?: string
          enabled?: boolean
          id?: string
          updated_at?: string
          webhook_secret?: string
        }
        Relationships: []
      }
      acremap_lots: {
        Row: {
          area_m2: number | null
          code: string
          id: string
          kind: string | null
          owner_id: string | null
          part: string | null
          payload: NonNullable<Json>
          plan_id: string
          received_at: string
        }
        ComputedFields: never
        Insert: {
          area_m2?: number | null
          code: string
          id: string
          kind?: string | null
          owner_id?: string | null
          part?: string | null
          payload?: NonNullable<Json>
          plan_id: string
          received_at?: string
        }
        Update: {
          area_m2?: number | null
          code?: string
          id?: string
          kind?: string | null
          owner_id?: string | null
          part?: string | null
          payload?: NonNullable<Json>
          plan_id?: string
          received_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "acremap_lots_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "acremap_morcellements"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_measurements: {
        Row: {
          area_m2: number
          created_at: string
          created_by: string
          device_profile: Json | null
          id: string
          measured_at: string | null
          notes: string | null
          offline_created: boolean
          parcelle_id: string
          perimeter_m: number
          points: NonNullable<Json>
          qa: Json | null
          status: string
          sync_state: string
          synced_at: string | null
          trace: NonNullable<Json>
          unit: string
          updated_at: string
          validated_at: string | null
          validated_by: string | null
        }
        ComputedFields: never
        Insert: {
          area_m2?: number
          created_at?: string
          created_by?: string
          device_profile?: Json | null
          id?: string
          measured_at?: string | null
          notes?: string | null
          offline_created?: boolean
          parcelle_id: string
          perimeter_m?: number
          points?: NonNullable<Json>
          qa?: Json | null
          status?: string
          sync_state?: string
          synced_at?: string | null
          trace?: NonNullable<Json>
          unit?: string
          updated_at?: string
          validated_at?: string | null
          validated_by?: string | null
        }
        Update: {
          area_m2?: number
          created_at?: string
          created_by?: string
          device_profile?: Json | null
          id?: string
          measured_at?: string | null
          notes?: string | null
          offline_created?: boolean
          parcelle_id?: string
          perimeter_m?: number
          points?: NonNullable<Json>
          qa?: Json | null
          status?: string
          sync_state?: string
          synced_at?: string | null
          trace?: NonNullable<Json>
          unit?: string
          updated_at?: string
          validated_at?: string | null
          validated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "acremap_measurements_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_morcellement_plans: {
        Row: {
          allocated_m2: number
          balance_error_m2: number
          config: NonNullable<Json>
          conforme: boolean
          convention_id: string | null
          created_at: string
          created_by: string
          id: string
          measurement_id: string | null
          notes: string | null
          parcelle_id: string
          reference: string | null
          result: NonNullable<Json>
          score: NonNullable<Json>
          status: string
          target_m2: number
          total_m2: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allocated_m2?: number
          balance_error_m2?: number
          config?: NonNullable<Json>
          conforme?: boolean
          convention_id?: string | null
          created_at?: string
          created_by?: string
          id?: string
          measurement_id?: string | null
          notes?: string | null
          parcelle_id: string
          reference?: string | null
          result?: NonNullable<Json>
          score?: NonNullable<Json>
          status?: string
          target_m2?: number
          total_m2?: number
          updated_at?: string
        }
        Update: {
          allocated_m2?: number
          balance_error_m2?: number
          config?: NonNullable<Json>
          conforme?: boolean
          convention_id?: string | null
          created_at?: string
          created_by?: string
          id?: string
          measurement_id?: string | null
          notes?: string | null
          parcelle_id?: string
          reference?: string | null
          result?: NonNullable<Json>
          score?: NonNullable<Json>
          status?: string
          target_m2?: number
          total_m2?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "acremap_morcellement_plans_convention_id_fkey"
            columns: ["convention_id"]
            isOneToOne: false
            referencedRelation: "conventions_foncieres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "acremap_morcellement_plans_measurement_id_fkey"
            columns: ["measurement_id"]
            isOneToOne: false
            referencedRelation: "acremap_measurements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "acremap_morcellement_plans_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_morcellements: {
        Row: {
          event_id: string | null
          id: string
          owner_id: string | null
          parcelle_id: string | null
          payload: NonNullable<Json>
          received_at: string
          reference: string | null
          source_updated_at: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          event_id?: string | null
          id: string
          owner_id?: string | null
          parcelle_id?: string | null
          payload?: NonNullable<Json>
          received_at?: string
          reference?: string | null
          source_updated_at?: string | null
          status?: string
        }
        Update: {
          event_id?: string | null
          id?: string
          owner_id?: string | null
          parcelle_id?: string | null
          payload?: NonNullable<Json>
          received_at?: string
          reference?: string | null
          source_updated_at?: string | null
          status?: string
        }
        Relationships: []
      }
      acremap_parcelle_photos: {
        Row: {
          caption: string | null
          created_at: string
          created_by: string
          id: string
          kind: string
          latitude: number | null
          longitude: number | null
          parcelle_id: string
          storage_path: string
          taken_at: string | null
        }
        ComputedFields: never
        Insert: {
          caption?: string | null
          created_at?: string
          created_by?: string
          id?: string
          kind?: string
          latitude?: number | null
          longitude?: number | null
          parcelle_id: string
          storage_path: string
          taken_at?: string | null
        }
        Update: {
          caption?: string | null
          created_at?: string
          created_by?: string
          id?: string
          kind?: string
          latitude?: number | null
          longitude?: number | null
          parcelle_id?: string
          storage_path?: string
          taken_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "acremap_parcelle_photos_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_partages: {
        Row: {
          area_ac_m2: number
          area_proprietaire_m2: number
          axis: string
          created_at: string
          created_by: string
          id: string
          part_ac: NonNullable<Json>
          part_proprietaire: NonNullable<Json>
          pct_ac: number
          plan_id: string
        }
        ComputedFields: never
        Insert: {
          area_ac_m2?: number
          area_proprietaire_m2?: number
          axis: string
          created_at?: string
          created_by?: string
          id?: string
          part_ac?: NonNullable<Json>
          part_proprietaire?: NonNullable<Json>
          pct_ac: number
          plan_id: string
        }
        Update: {
          area_ac_m2?: number
          area_proprietaire_m2?: number
          axis?: string
          created_at?: string
          created_by?: string
          id?: string
          part_ac?: NonNullable<Json>
          part_proprietaire?: NonNullable<Json>
          pct_ac?: number
          plan_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "acremap_partages_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "acremap_morcellement_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      acremap_voies: {
        Row: {
          area_m2: number
          axis: string | null
          created_at: string
          created_by: string
          id: string
          kind: string
          plan_id: string
          polygon: NonNullable<Json>
          width_m: number
        }
        ComputedFields: never
        Insert: {
          area_m2?: number
          axis?: string | null
          created_at?: string
          created_by?: string
          id?: string
          kind: string
          plan_id: string
          polygon?: NonNullable<Json>
          width_m: number
        }
        Update: {
          area_m2?: number
          axis?: string | null
          created_at?: string
          created_by?: string
          id?: string
          kind?: string
          plan_id?: string
          polygon?: NonNullable<Json>
          width_m?: number
        }
        Relationships: [
          {
            foreignKeyName: "acremap_voies_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "acremap_morcellement_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      activity_journal: {
        Row: {
          action_label: string
          actor_id: string | null
          actor_label: string
          detail: NonNullable<Json>
          id: string
          module_label: string
          occurred_at: string
          summary: string
        }
        ComputedFields: never
        Insert: {
          action_label: string
          actor_id?: string | null
          actor_label?: string
          detail?: NonNullable<Json>
          id?: string
          module_label?: string
          occurred_at?: string
          summary: string
        }
        Update: {
          action_label?: string
          actor_id?: string | null
          actor_label?: string
          detail?: NonNullable<Json>
          id?: string
          module_label?: string
          occurred_at?: string
          summary?: string
        }
        Relationships: []
      }
      activity_notes: {
        Row: {
          action: string
          created_at: string | null
          entity_id: string
          entity_type: string
          id: string
          note: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string | null
          entity_id: string
          entity_type: string
          id?: string
          note?: string | null
          user_id: string
        }
        Update: {
          action?: string
          created_at?: string | null
          entity_id?: string
          entity_type?: string
          id?: string
          note?: string | null
          user_id?: string
        }
        Relationships: []
      }
      admin_audit_logs: {
        Row: {
          acteur_libelle: string | null
          acteur_user_id: string | null
          action: string
          ancienne_valeur: Json | null
          cible_libelle: string | null
          cible_user_id: string | null
          created_at: string
          details: string | null
          entite: string
          entite_id: string | null
          id: string
          ip_address: string | null
          nouvelle_valeur: Json | null
          source: string
          statut: string
          user_agent: string | null
        }
        ComputedFields: never
        Insert: {
          acteur_libelle?: string | null
          acteur_user_id?: string | null
          action: string
          ancienne_valeur?: Json | null
          cible_libelle?: string | null
          cible_user_id?: string | null
          created_at?: string
          details?: string | null
          entite: string
          entite_id?: string | null
          id?: string
          ip_address?: string | null
          nouvelle_valeur?: Json | null
          source?: string
          statut?: string
          user_agent?: string | null
        }
        Update: {
          acteur_libelle?: string | null
          acteur_user_id?: string | null
          action?: string
          ancienne_valeur?: Json | null
          cible_libelle?: string | null
          cible_user_id?: string | null
          created_at?: string
          details?: string | null
          entite?: string
          entite_id?: string | null
          id?: string
          ip_address?: string | null
          nouvelle_valeur?: Json | null
          source?: string
          statut?: string
          user_agent?: string | null
        }
        Relationships: []
      }
      app_permissions: {
        Row: {
          actif: boolean
          action: string
          code: string
          created_at: string
          description: string
          libelle: string
          module: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          action: string
          code: string
          created_at?: string
          description?: string
          libelle: string
          module: string
          updated_at?: string
        }
        Update: {
          actif?: boolean
          action?: string
          code?: string
          created_at?: string
          description?: string
          libelle?: string
          module?: string
          updated_at?: string
        }
        Relationships: []
      }
      app_roles: {
        Row: {
          actif: boolean
          code: string
          court: string | null
          created_at: string
          description: string | null
          libelle_couverture: string
          niveau: number
          niveau_couverture: string
          niveau_label: string | null
          nom: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          code: string
          court?: string | null
          created_at?: string
          description?: string | null
          libelle_couverture?: string
          niveau?: number
          niveau_couverture?: string
          niveau_label?: string | null
          nom: string
          updated_at?: string
        }
        Update: {
          actif?: boolean
          code?: string
          court?: string | null
          created_at?: string
          description?: string | null
          libelle_couverture?: string
          niveau?: number
          niveau_couverture?: string
          niveau_label?: string | null
          nom?: string
          updated_at?: string
        }
        Relationships: []
      }
      beneficiaire_attributions: {
        Row: {
          client_id: string
          created_at: string
          created_by: string | null
          id: string
          notes: string | null
          parcelle_id: string
          plantation_id: string | null
          reference_acte: string | null
          role_attribution: string
          statut: string
          surface_attribuee_ha: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          created_by?: string | null
          id?: string
          notes?: string | null
          parcelle_id: string
          plantation_id?: string | null
          reference_acte?: string | null
          role_attribution?: string
          statut?: string
          surface_attribuee_ha: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          client_id?: string
          created_at?: string
          created_by?: string | null
          id?: string
          notes?: string | null
          parcelle_id?: string
          plantation_id?: string | null
          reference_acte?: string | null
          role_attribution?: string
          statut?: string
          surface_attribuee_ha?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "beneficiaire_attributions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beneficiaire_attributions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "beneficiaire_attributions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "beneficiaire_attributions_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beneficiaire_attributions_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
        ]
      }
      beneficiaire_documents: {
        Row: {
          categorie: string
          client_id: string
          created_at: string
          created_by: string | null
          document_type: string
          fichier_url: string | null
          id: string
          libelle: string
          metadata: NonNullable<Json>
          parcelle_id: string | null
          plantation_id: string | null
          proprietaire_id: string | null
          source_reference: string | null
          statut: string
          storage_bucket: string | null
          storage_path: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          categorie?: string
          client_id: string
          created_at?: string
          created_by?: string | null
          document_type: string
          fichier_url?: string | null
          id?: string
          libelle: string
          metadata?: NonNullable<Json>
          parcelle_id?: string | null
          plantation_id?: string | null
          proprietaire_id?: string | null
          source_reference?: string | null
          statut?: string
          storage_bucket?: string | null
          storage_path?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          categorie?: string
          client_id?: string
          created_at?: string
          created_by?: string | null
          document_type?: string
          fichier_url?: string | null
          id?: string
          libelle?: string
          metadata?: NonNullable<Json>
          parcelle_id?: string | null
          plantation_id?: string | null
          proprietaire_id?: string | null
          source_reference?: string | null
          statut?: string
          storage_bucket?: string | null
          storage_path?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "beneficiaire_documents_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beneficiaire_documents_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "beneficiaire_documents_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "beneficiaire_documents_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beneficiaire_documents_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beneficiaire_documents_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
        ]
      }
      bonus_referencement: {
        Row: {
          applique_le: string | null
          created_at: string
          filleul_client_id: string
          hectares: number
          id: string
          paiement_id: string | null
          pourcentage_par_ha: number
          pourcentage_reduction: number
          referent_client_id: string
          statut: string
        }
        ComputedFields: never
        Insert: {
          applique_le?: string | null
          created_at?: string
          filleul_client_id: string
          hectares: number
          id?: string
          paiement_id?: string | null
          pourcentage_par_ha: number
          pourcentage_reduction: number
          referent_client_id: string
          statut?: string
        }
        Update: {
          applique_le?: string | null
          created_at?: string
          filleul_client_id?: string
          hectares?: number
          id?: string
          paiement_id?: string | null
          pourcentage_par_ha?: number
          pourcentage_reduction?: number
          referent_client_id?: string
          statut?: string
        }
        Relationships: [
          {
            foreignKeyName: "bonus_referencement_filleul_client_id_fkey"
            columns: ["filleul_client_id"]
            isOneToOne: true
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bonus_referencement_filleul_client_id_fkey"
            columns: ["filleul_client_id"]
            isOneToOne: true
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "bonus_referencement_filleul_client_id_fkey"
            columns: ["filleul_client_id"]
            isOneToOne: true
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "bonus_referencement_referent_client_id_fkey"
            columns: ["referent_client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bonus_referencement_referent_client_id_fkey"
            columns: ["referent_client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "bonus_referencement_referent_client_id_fkey"
            columns: ["referent_client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      campements: {
        Row: {
          annee: number
          code: string | null
          created_at: string
          est_actif: boolean
          id: string
          latitude: number | null
          longitude: number | null
          nom: string
          population: number | null
          source: string
          sous_prefecture_id: string | null
          type: string
          village_noyau_id: string | null
        }
        ComputedFields: never
        Insert: {
          annee?: number
          code?: string | null
          created_at?: string
          est_actif?: boolean
          id?: string
          latitude?: number | null
          longitude?: number | null
          nom: string
          population?: number | null
          source?: string
          sous_prefecture_id?: string | null
          type?: string
          village_noyau_id?: string | null
        }
        Update: {
          annee?: number
          code?: string | null
          created_at?: string
          est_actif?: boolean
          id?: string
          latitude?: number | null
          longitude?: number | null
          nom?: string
          population?: number | null
          source?: string
          sous_prefecture_id?: string | null
          type?: string
          village_noyau_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "campements_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_village_noyau_id_fkey"
            columns: ["village_noyau_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_village_noyau_id_fkey"
            columns: ["village_noyau_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      cartes_personnel: {
        Row: {
          code_verification: string
          created_at: string
          created_by: string | null
          date_delivrance: string
          date_expiration: string | null
          departement: string | null
          id: string
          matricule: string
          mission: string | null
          notes: string | null
          photo_url: string | null
          poste: string | null
          profile_id: string
          role_code: string | null
          statut: string
          statut_agent: string | null
          type_contrat: string | null
          updated_at: string
          updated_by: string | null
          zone_intervention: string | null
        }
        ComputedFields: never
        Insert: {
          code_verification?: string
          created_at?: string
          created_by?: string | null
          date_delivrance?: string
          date_expiration?: string | null
          departement?: string | null
          id?: string
          matricule: string
          mission?: string | null
          notes?: string | null
          photo_url?: string | null
          poste?: string | null
          profile_id: string
          role_code?: string | null
          statut?: string
          statut_agent?: string | null
          type_contrat?: string | null
          updated_at?: string
          updated_by?: string | null
          zone_intervention?: string | null
        }
        Update: {
          code_verification?: string
          created_at?: string
          created_by?: string | null
          date_delivrance?: string
          date_expiration?: string | null
          departement?: string | null
          id?: string
          matricule?: string
          mission?: string | null
          notes?: string | null
          photo_url?: string | null
          poste?: string | null
          profile_id?: string
          role_code?: string | null
          statut?: string
          statut_agent?: string | null
          type_contrat?: string | null
          updated_at?: string
          updated_by?: string | null
          zone_intervention?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "cartes_personnel_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      central_mail_settings: {
        Row: {
          credential_key_version: number
          display_name: string
          email_address: string
          enabled: boolean
          id: boolean
          last_test_at: string | null
          last_test_status: string | null
          password_ciphertext: string
          password_iv: string
          password_tag: string
          smtp_host: string
          smtp_port: number
          smtp_secure: boolean
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          credential_key_version?: number
          display_name?: string
          email_address?: string
          enabled?: boolean
          id?: boolean
          last_test_at?: string | null
          last_test_status?: string | null
          password_ciphertext: string
          password_iv: string
          password_tag: string
          smtp_host?: string
          smtp_port?: number
          smtp_secure?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          credential_key_version?: number
          display_name?: string
          email_address?: string
          enabled?: boolean
          id?: boolean
          last_test_at?: string | null
          last_test_status?: string | null
          password_ciphertext?: string
          password_iv?: string
          password_tag?: string
          smtp_host?: string
          smtp_port?: number
          smtp_secure?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      client_account_provision_outbox: {
        Row: {
          claimed_at: string | null
          client_id: string
          created_at: string
          derniere_erreur: string | null
          id: string
          processed_at: string | null
          statut: string
          tentatives: number
        }
        ComputedFields: never
        Insert: {
          claimed_at?: string | null
          client_id: string
          created_at?: string
          derniere_erreur?: string | null
          id?: string
          processed_at?: string | null
          statut?: string
          tentatives?: number
        }
        Update: {
          claimed_at?: string | null
          client_id?: string
          created_at?: string
          derniere_erreur?: string | null
          id?: string
          processed_at?: string | null
          statut?: string
          tentatives?: number
        }
        Relationships: [
          {
            foreignKeyName: "client_account_provision_outbox_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_account_provision_outbox_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_account_provision_outbox_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      client_acquisition_change_audit: {
        Row: {
          acquisition_id: string | null
          after_acquisition: Json | null
          after_client: NonNullable<Json>
          before_acquisition: Json | null
          before_client: NonNullable<Json>
          change_source: string
          changed_at: string
          changed_by: string | null
          changed_fields: string[]
          client_id: string
          id: string
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          after_acquisition?: Json | null
          after_client: NonNullable<Json>
          before_acquisition?: Json | null
          before_client: NonNullable<Json>
          change_source?: string
          changed_at?: string
          changed_by?: string | null
          changed_fields?: string[]
          client_id: string
          id?: string
        }
        Update: {
          acquisition_id?: string | null
          after_acquisition?: Json | null
          after_client?: NonNullable<Json>
          before_acquisition?: Json | null
          before_client?: NonNullable<Json>
          change_source?: string
          changed_at?: string
          changed_by?: string | null
          changed_fields?: string[]
          client_id?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "client_acquisition_change_audit_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisition_change_audit_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_acquisition_change_audit_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_acquisition_change_audit_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      client_contract_adjustment_credits: {
        Row: {
          client_id: string
          created_at: string
          created_by: string | null
          credit_amount: number
          id: string
          metadata: NonNullable<Json>
          new_contract_amount: number
          new_surface_ha: number
          previous_contract_amount: number
          previous_surface_ha: number
          reason: string
          status: string
          validated_paid_amount: number
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          created_by?: string | null
          credit_amount: number
          id?: string
          metadata?: NonNullable<Json>
          new_contract_amount: number
          new_surface_ha: number
          previous_contract_amount: number
          previous_surface_ha: number
          reason?: string
          status?: string
          validated_paid_amount: number
        }
        Update: {
          client_id?: string
          created_at?: string
          created_by?: string | null
          credit_amount?: number
          id?: string
          metadata?: NonNullable<Json>
          new_contract_amount?: number
          new_surface_ha?: number
          previous_contract_amount?: number
          previous_surface_ha?: number
          reason?: string
          status?: string
          validated_paid_amount?: number
        }
        Relationships: [
          {
            foreignKeyName: "client_contract_adjustment_credits_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_contract_adjustment_credits_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_contract_adjustment_credits_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      client_contracts: {
        Row: {
          client_id: string
          created_at: string
          date_signature: string | null
          fichier_url: string | null
          id: string
          metadata: NonNullable<Json>
          observations: string | null
          reference: string | null
          statut: string
          type_contrat: string
          updated_at: string
          valide_at: string | null
          valide_par: string | null
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          date_signature?: string | null
          fichier_url?: string | null
          id?: string
          metadata?: NonNullable<Json>
          observations?: string | null
          reference?: string | null
          statut?: string
          type_contrat: string
          updated_at?: string
          valide_at?: string | null
          valide_par?: string | null
        }
        Update: {
          client_id?: string
          created_at?: string
          date_signature?: string | null
          fichier_url?: string | null
          id?: string
          metadata?: NonNullable<Json>
          observations?: string | null
          reference?: string | null
          statut?: string
          type_contrat?: string
          updated_at?: string
          valide_at?: string | null
          valide_par?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "client_contracts_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_contracts_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_contracts_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      client_cotitulaires_mandataires: {
        Row: {
          actif: boolean
          adresse: string | null
          civilite: string | null
          client_id: string
          created_at: string
          created_by: string | null
          date_delivrance_piece: string | null
          date_naissance: string | null
          departement_id: string | null
          district_id: string | null
          email: string | null
          id: string
          lien_client: string | null
          lieu_naissance: string | null
          nationalite: string | null
          nom: string
          numero_piece: string | null
          photo_profil_url: string | null
          piece_recto_url: string | null
          piece_verso_url: string | null
          prenoms: string | null
          procuration_url: string | null
          region_id: string | null
          sous_prefecture_id: string | null
          telephone: string | null
          telephone_indicatif: string | null
          telephone_local: string | null
          type_piece: string | null
          type_relation: string | null
          updated_at: string
          updated_by: string | null
          village_id: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          adresse?: string | null
          civilite?: string | null
          client_id: string
          created_at?: string
          created_by?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          id?: string
          lien_client?: string | null
          lieu_naissance?: string | null
          nationalite?: string | null
          nom: string
          numero_piece?: string | null
          photo_profil_url?: string | null
          piece_recto_url?: string | null
          piece_verso_url?: string | null
          prenoms?: string | null
          procuration_url?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          type_piece?: string | null
          type_relation?: string | null
          updated_at?: string
          updated_by?: string | null
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          actif?: boolean
          adresse?: string | null
          civilite?: string | null
          client_id?: string
          created_at?: string
          created_by?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          id?: string
          lien_client?: string | null
          lieu_naissance?: string | null
          nationalite?: string | null
          nom?: string
          numero_piece?: string | null
          photo_profil_url?: string | null
          piece_recto_url?: string | null
          piece_verso_url?: string | null
          prenoms?: string | null
          procuration_url?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          type_piece?: string | null
          type_relation?: string | null
          updated_at?: string
          updated_by?: string | null
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "client_cotitulaires_mandataires_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_cotitulaires_mandataires_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      client_monnaie_mouvements: {
        Row: {
          client_id: string
          created_at: string
          created_by: string | null
          id: string
          jours_equivalents: number
          montant: number
          motif: string | null
          paiement_rachats_id: string | null
          paiement_source_id: string | null
          taux_journalier: number
          type_mouvement: string
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          created_by?: string | null
          id?: string
          jours_equivalents?: number
          montant: number
          motif?: string | null
          paiement_rachats_id?: string | null
          paiement_source_id?: string | null
          taux_journalier: number
          type_mouvement: string
        }
        Update: {
          client_id?: string
          created_at?: string
          created_by?: string | null
          id?: string
          jours_equivalents?: number
          montant?: number
          motif?: string | null
          paiement_rachats_id?: string | null
          paiement_source_id?: string | null
          taux_journalier?: number
          type_mouvement?: string
        }
        Relationships: [
          {
            foreignKeyName: "client_monnaie_mouvements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_monnaie_mouvements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_monnaie_mouvements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_monnaie_mouvements_paiement_rachats_id_fkey"
            columns: ["paiement_rachats_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_monnaie_mouvements_paiement_source_id_fkey"
            columns: ["paiement_source_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
        ]
      }
      client_portal_access_codes: {
        Row: {
          client_id: string
          code_hash: string
          code_salt: string
          created_at: string
          failed_attempts: number
          id: string
          last_verified_at: string | null
          locked_until: string | null
          set_at: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          client_id: string
          code_hash: string
          code_salt: string
          created_at?: string
          failed_attempts?: number
          id?: string
          last_verified_at?: string | null
          locked_until?: string | null
          set_at?: string
          updated_at?: string
        }
        Update: {
          client_id?: string
          code_hash?: string
          code_salt?: string
          created_at?: string
          failed_attempts?: number
          id?: string
          last_verified_at?: string | null
          locked_until?: string | null
          set_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "client_portal_access_codes_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_portal_access_codes_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_portal_access_codes_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      client_portal_sessions: {
        Row: {
          client_id: string
          created_at: string
          expires_at: string
          id: string
          ip_address: string | null
          last_seen_at: string
          revoked_at: string | null
          token_hash: string
          user_agent: string | null
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          expires_at: string
          id?: string
          ip_address?: string | null
          last_seen_at?: string
          revoked_at?: string | null
          token_hash: string
          user_agent?: string | null
        }
        Update: {
          client_id?: string
          created_at?: string
          expires_at?: string
          id?: string
          ip_address?: string | null
          last_seen_at?: string
          revoked_at?: string | null
          token_hash?: string
          user_agent?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "client_portal_sessions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_portal_sessions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "client_portal_sessions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      clients: {
        Row: {
          annee_contrat: number | null
          banque_operateur: string | null
          campement_id: string | null
          civilite: string | null
          code_sp_contrat: string | null
          commercial_id: string | null
          compte_actif: boolean
          contact_urgence_nom: string | null
          contact_urgence_telephone: string | null
          contrat_accompagnement_statut: string
          contrat_acquisition_statut: string
          contrat_debut_at: string | null
          contrat_fin_at: string | null
          contrat_solde_at: string | null
          created_at: string | null
          created_by: string | null
          date_delivrance_piece: string | null
          date_naissance: string | null
          denomination_sociale: string | null
          departement_id: string | null
          district_id: string | null
          documents_valides_at: string | null
          domicile: string | null
          domicile_residence: string | null
          duree_paiement_mois: number | null
          echeancier: Json | null
          email: string | null
          famille_offre: string | null
          fichier_piece_recto_url: string | null
          fichier_piece_url: string | null
          fichier_piece_verso_url: string | null
          forme_juridique_code: string | null
          formule_code: string | null
          formule_nom: string | null
          gestion_type: string | null
          has_referrer: boolean
          id: string
          id_unique: string | null
          is_internal: boolean
          jours_contrat_total: number
          jours_payes: number
          jours_retard: number
          latitude: number | null
          lieu_delivrance_piece: string | null
          lieu_naissance: string | null
          localite: string | null
          longitude: number | null
          lot_id: string | null
          mensualite_montant: number | null
          mensualite_par_ha: number | null
          metadata: NonNullable<Json>
          mode_paiement: string
          montant_pi_par_ha: number | null
          montant_pi_total: number | null
          montant_promo_applique: number
          montant_total_contrat: number
          montant_total_par_ha: number | null
          nationalite: string | null
          nature_organisation_code: string | null
          necessite_foncier_client: boolean | null
          nom: string | null
          nom_complet: string | null
          nom_mere: string | null
          nom_pere: string | null
          nom_titulaire_compte: string | null
          nombre_membres: number | null
          nombre_plantations: number | null
          notes: string | null
          numero_compte: string | null
          numero_contrat: string | null
          numero_enregistrement: string | null
          numero_ordre_global: number | null
          numero_piece: string | null
          offre_code: string | null
          offre_id: string | null
          offre_nom: string | null
          offre_snapshot: NonNullable<Json>
          paiement_initial_montant: number
          paiement_initial_paye_at: string | null
          paiement_personnalise: NonNullable<Json>
          parcelle_id: string | null
          parcours_code: string | null
          phase_actuelle: string
          photo_profil_url: string | null
          pi_paye_at: string | null
          piece_validite_at: string | null
          prenoms: string | null
          prochaine_echeance: string | null
          profession: string | null
          promotion_id: string | null
          proprietaire_id: string | null
          referrer_client_id: string | null
          referrer_identifier_snapshot: string | null
          referrer_name_snapshot: string | null
          referrer_phone_snapshot: string | null
          region_id: string | null
          responsable_legal_nom: string | null
          responsable_legal_prenoms: string | null
          responsable_legal_telephone: string | null
          sous_prefecture_id: string | null
          statut: string | null
          statut_global: string | null
          statut_marital: string | null
          statut_technique: string | null
          superficie_ha: number | null
          surface_plantee_ha: number
          taux_journalier_ha: number
          telephone: string
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          total_hectares: number | null
          type_client: string | null
          type_client_foncier: string | null
          type_compte: string | null
          type_personne: string
          type_piece: string | null
          updated_at: string | null
          updated_by: string | null
          user_id: string | null
          validation_at: string | null
          validation_commentaire: string | null
          validation_demande_at: string | null
          validation_par: string | null
          validation_statut: string
          village_id: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          annee_contrat?: number | null
          banque_operateur?: string | null
          campement_id?: string | null
          civilite?: string | null
          code_sp_contrat?: string | null
          commercial_id?: string | null
          compte_actif?: boolean
          contact_urgence_nom?: string | null
          contact_urgence_telephone?: string | null
          contrat_accompagnement_statut?: string
          contrat_acquisition_statut?: string
          contrat_debut_at?: string | null
          contrat_fin_at?: string | null
          contrat_solde_at?: string | null
          created_at?: string | null
          created_by?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          documents_valides_at?: string | null
          domicile?: string | null
          domicile_residence?: string | null
          duree_paiement_mois?: number | null
          echeancier?: Json | null
          email?: string | null
          famille_offre?: string | null
          fichier_piece_recto_url?: string | null
          fichier_piece_url?: string | null
          fichier_piece_verso_url?: string | null
          forme_juridique_code?: string | null
          formule_code?: string | null
          formule_nom?: string | null
          gestion_type?: string | null
          has_referrer?: boolean
          id?: string
          id_unique?: string | null
          is_internal?: boolean
          jours_contrat_total?: number
          jours_payes?: number
          jours_retard?: number
          latitude?: number | null
          lieu_delivrance_piece?: string | null
          lieu_naissance?: string | null
          localite?: string | null
          longitude?: number | null
          lot_id?: string | null
          mensualite_montant?: number | null
          mensualite_par_ha?: number | null
          metadata?: NonNullable<Json>
          mode_paiement?: string
          montant_pi_par_ha?: number | null
          montant_pi_total?: number | null
          montant_promo_applique?: number
          montant_total_contrat?: number
          montant_total_par_ha?: number | null
          nationalite?: string | null
          nature_organisation_code?: string | null
          necessite_foncier_client?: boolean | null
          nom?: string | null
          nom_complet?: string | null
          nom_mere?: string | null
          nom_pere?: string | null
          nom_titulaire_compte?: string | null
          nombre_membres?: number | null
          nombre_plantations?: number | null
          notes?: string | null
          numero_compte?: string | null
          numero_contrat?: string | null
          numero_enregistrement?: string | null
          numero_ordre_global?: number | null
          numero_piece?: string | null
          offre_code?: string | null
          offre_id?: string | null
          offre_nom?: string | null
          offre_snapshot?: NonNullable<Json>
          paiement_initial_montant?: number
          paiement_initial_paye_at?: string | null
          paiement_personnalise?: NonNullable<Json>
          parcelle_id?: string | null
          parcours_code?: string | null
          phase_actuelle?: string
          photo_profil_url?: string | null
          pi_paye_at?: string | null
          piece_validite_at?: string | null
          prenoms?: string | null
          prochaine_echeance?: string | null
          profession?: string | null
          promotion_id?: string | null
          proprietaire_id?: string | null
          referrer_client_id?: string | null
          referrer_identifier_snapshot?: string | null
          referrer_name_snapshot?: string | null
          referrer_phone_snapshot?: string | null
          region_id?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_global?: string | null
          statut_marital?: string | null
          statut_technique?: string | null
          superficie_ha?: number | null
          surface_plantee_ha?: number
          taux_journalier_ha?: number
          telephone: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          total_hectares?: number | null
          type_client?: string | null
          type_client_foncier?: string | null
          type_compte?: string | null
          type_personne?: string
          type_piece?: string | null
          updated_at?: string | null
          updated_by?: string | null
          user_id?: string | null
          validation_at?: string | null
          validation_commentaire?: string | null
          validation_demande_at?: string | null
          validation_par?: string | null
          validation_statut?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          annee_contrat?: number | null
          banque_operateur?: string | null
          campement_id?: string | null
          civilite?: string | null
          code_sp_contrat?: string | null
          commercial_id?: string | null
          compte_actif?: boolean
          contact_urgence_nom?: string | null
          contact_urgence_telephone?: string | null
          contrat_accompagnement_statut?: string
          contrat_acquisition_statut?: string
          contrat_debut_at?: string | null
          contrat_fin_at?: string | null
          contrat_solde_at?: string | null
          created_at?: string | null
          created_by?: string | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          documents_valides_at?: string | null
          domicile?: string | null
          domicile_residence?: string | null
          duree_paiement_mois?: number | null
          echeancier?: Json | null
          email?: string | null
          famille_offre?: string | null
          fichier_piece_recto_url?: string | null
          fichier_piece_url?: string | null
          fichier_piece_verso_url?: string | null
          forme_juridique_code?: string | null
          formule_code?: string | null
          formule_nom?: string | null
          gestion_type?: string | null
          has_referrer?: boolean
          id?: string
          id_unique?: string | null
          is_internal?: boolean
          jours_contrat_total?: number
          jours_payes?: number
          jours_retard?: number
          latitude?: number | null
          lieu_delivrance_piece?: string | null
          lieu_naissance?: string | null
          localite?: string | null
          longitude?: number | null
          lot_id?: string | null
          mensualite_montant?: number | null
          mensualite_par_ha?: number | null
          metadata?: NonNullable<Json>
          mode_paiement?: string
          montant_pi_par_ha?: number | null
          montant_pi_total?: number | null
          montant_promo_applique?: number
          montant_total_contrat?: number
          montant_total_par_ha?: number | null
          nationalite?: string | null
          nature_organisation_code?: string | null
          necessite_foncier_client?: boolean | null
          nom?: string | null
          nom_complet?: string | null
          nom_mere?: string | null
          nom_pere?: string | null
          nom_titulaire_compte?: string | null
          nombre_membres?: number | null
          nombre_plantations?: number | null
          notes?: string | null
          numero_compte?: string | null
          numero_contrat?: string | null
          numero_enregistrement?: string | null
          numero_ordre_global?: number | null
          numero_piece?: string | null
          offre_code?: string | null
          offre_id?: string | null
          offre_nom?: string | null
          offre_snapshot?: NonNullable<Json>
          paiement_initial_montant?: number
          paiement_initial_paye_at?: string | null
          paiement_personnalise?: NonNullable<Json>
          parcelle_id?: string | null
          parcours_code?: string | null
          phase_actuelle?: string
          photo_profil_url?: string | null
          pi_paye_at?: string | null
          piece_validite_at?: string | null
          prenoms?: string | null
          prochaine_echeance?: string | null
          profession?: string | null
          promotion_id?: string | null
          proprietaire_id?: string | null
          referrer_client_id?: string | null
          referrer_identifier_snapshot?: string | null
          referrer_name_snapshot?: string | null
          referrer_phone_snapshot?: string | null
          region_id?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_global?: string | null
          statut_marital?: string | null
          statut_technique?: string | null
          superficie_ha?: number | null
          surface_plantee_ha?: number
          taux_journalier_ha?: number
          telephone?: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          total_hectares?: number | null
          type_client?: string | null
          type_client_foncier?: string | null
          type_compte?: string | null
          type_personne?: string
          type_piece?: string | null
          updated_at?: string | null
          updated_by?: string | null
          user_id?: string | null
          validation_at?: string | null
          validation_commentaire?: string | null
          validation_demande_at?: string | null
          validation_par?: string | null
          validation_statut?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "clients_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_commercial_id_fkey"
            columns: ["commercial_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "clients_commercial_id_fkey"
            columns: ["commercial_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "clients_commercial_id_fkey"
            columns: ["commercial_id"]
            isOneToOne: false
            referencedRelation: "v_portefeuille_commissions"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "clients_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_promotion_id_fkey"
            columns: ["promotion_id"]
            isOneToOne: false
            referencedRelation: "promotions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "clients_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "clients_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      commission_payment_allocations: {
        Row: {
          amount: number
          commission_id: string
          created_at: string
          id: string
          transaction_id: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          commission_id: string
          created_at?: string
          id?: string
          transaction_id: string
        }
        Update: {
          amount?: number
          commission_id?: string
          created_at?: string
          id?: string
          transaction_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "commission_payment_allocations_commission_id_fkey"
            columns: ["commission_id"]
            isOneToOne: false
            referencedRelation: "commissions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commission_payment_allocations_commission_id_fkey"
            columns: ["commission_id"]
            isOneToOne: false
            referencedRelation: "v_portefeuille_commissions"
            referencedColumns: ["commission_id"]
          },
          {
            foreignKeyName: "commission_payment_allocations_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      commissions: {
        Row: {
          annee_contrat: number | null
          client_id: string | null
          created_at: string | null
          date_calcul: string | null
          date_validation: string | null
          id: string
          intervention_id: string | null
          montant_base: number | null
          montant_commission: number | null
          offre_code: string | null
          paiement_id: string | null
          periode: string | null
          plantation_id: string | null
          profile_id: string | null
          statut: string | null
          taux_applique: number | null
          taux_commission: number | null
          type_commission: string
          valide_par: string | null
        }
        ComputedFields: never
        Insert: {
          annee_contrat?: number | null
          client_id?: string | null
          created_at?: string | null
          date_calcul?: string | null
          date_validation?: string | null
          id?: string
          intervention_id?: string | null
          montant_base?: number | null
          montant_commission?: number | null
          offre_code?: string | null
          paiement_id?: string | null
          periode?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          statut?: string | null
          taux_applique?: number | null
          taux_commission?: number | null
          type_commission: string
          valide_par?: string | null
        }
        Update: {
          annee_contrat?: number | null
          client_id?: string | null
          created_at?: string | null
          date_calcul?: string | null
          date_validation?: string | null
          id?: string
          intervention_id?: string | null
          montant_base?: number | null
          montant_commission?: number | null
          offre_code?: string | null
          paiement_id?: string | null
          periode?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          statut?: string | null
          taux_applique?: number | null
          taux_commission?: number | null
          type_commission?: string
          valide_par?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "commissions_intervention_id_fkey"
            columns: ["intervention_id"]
            isOneToOne: false
            referencedRelation: "interventions_techniques"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      configurations_systeme: {
        Row: {
          categorie: string
          cle: string
          created_at: string
          description: string | null
          id: string
          modifiable: boolean
          type_valeur: string
          updated_at: string
          valeur: string
        }
        ComputedFields: never
        Insert: {
          categorie?: string
          cle: string
          created_at?: string
          description?: string | null
          id?: string
          modifiable?: boolean
          type_valeur?: string
          updated_at?: string
          valeur?: string
        }
        Update: {
          categorie?: string
          cle?: string
          created_at?: string
          description?: string | null
          id?: string
          modifiable?: boolean
          type_valeur?: string
          updated_at?: string
          valeur?: string
        }
        Relationships: []
      }
      contract_approvals: {
        Row: {
          acted_at: string | null
          acted_by: string | null
          assigned_profile_id: string | null
          comment: string | null
          contract_id: string
          created_at: string
          department: string | null
          id: string
          required_permission: string
          status: string
          step_order: number
        }
        ComputedFields: never
        Insert: {
          acted_at?: string | null
          acted_by?: string | null
          assigned_profile_id?: string | null
          comment?: string | null
          contract_id: string
          created_at?: string
          department?: string | null
          id?: string
          required_permission: string
          status?: string
          step_order: number
        }
        Update: {
          acted_at?: string | null
          acted_by?: string | null
          assigned_profile_id?: string | null
          comment?: string | null
          contract_id?: string
          created_at?: string
          department?: string | null
          id?: string
          required_permission?: string
          status?: string
          step_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "contract_approvals_assigned_profile_id_fkey"
            columns: ["assigned_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "contract_approvals_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "contract_records"
            referencedColumns: ["id"]
          },
        ]
      }
      contract_records: {
        Row: {
          account_request_id: string | null
          approved_at: string | null
          approved_by: string | null
          client_id: string | null
          contract_data: NonNullable<Json>
          contract_type: string
          created_at: string
          document_finalized_at: string | null
          document_finalized_by: string | null
          document_generation_version: number
          extracted_fields: NonNullable<Json>
          generated_document_path: string | null
          id: string
          identity_back_path: string | null
          identity_data: NonNullable<Json>
          identity_front_path: string | null
          identity_number: string | null
          identity_portrait_path: string | null
          identity_type: string | null
          intake_mode: string
          metadata: NonNullable<Json>
          owner_auth_user_id: string | null
          reference: string
          rejected_at: string | null
          rejected_by: string | null
          rejection_reason: string | null
          signature_path: string | null
          signed_at: string | null
          source_scan_paths: string[]
          status: string
          subject_email: string | null
          subject_name: string | null
          subject_phone: string | null
          submitted_at: string | null
          template_key: string | null
          template_version: string | null
          updated_at: string
          validated_document_path: string | null
          validated_document_sha256: string | null
          verification_code: string | null
        }
        ComputedFields: never
        Insert: {
          account_request_id?: string | null
          approved_at?: string | null
          approved_by?: string | null
          client_id?: string | null
          contract_data?: NonNullable<Json>
          contract_type: string
          created_at?: string
          document_finalized_at?: string | null
          document_finalized_by?: string | null
          document_generation_version?: number
          extracted_fields?: NonNullable<Json>
          generated_document_path?: string | null
          id?: string
          identity_back_path?: string | null
          identity_data?: NonNullable<Json>
          identity_front_path?: string | null
          identity_number?: string | null
          identity_portrait_path?: string | null
          identity_type?: string | null
          intake_mode?: string
          metadata?: NonNullable<Json>
          owner_auth_user_id?: string | null
          reference?: string
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          signature_path?: string | null
          signed_at?: string | null
          source_scan_paths?: string[]
          status?: string
          subject_email?: string | null
          subject_name?: string | null
          subject_phone?: string | null
          submitted_at?: string | null
          template_key?: string | null
          template_version?: string | null
          updated_at?: string
          validated_document_path?: string | null
          validated_document_sha256?: string | null
          verification_code?: string | null
        }
        Update: {
          account_request_id?: string | null
          approved_at?: string | null
          approved_by?: string | null
          client_id?: string | null
          contract_data?: NonNullable<Json>
          contract_type?: string
          created_at?: string
          document_finalized_at?: string | null
          document_finalized_by?: string | null
          document_generation_version?: number
          extracted_fields?: NonNullable<Json>
          generated_document_path?: string | null
          id?: string
          identity_back_path?: string | null
          identity_data?: NonNullable<Json>
          identity_front_path?: string | null
          identity_number?: string | null
          identity_portrait_path?: string | null
          identity_type?: string | null
          intake_mode?: string
          metadata?: NonNullable<Json>
          owner_auth_user_id?: string | null
          reference?: string
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          signature_path?: string | null
          signed_at?: string | null
          source_scan_paths?: string[]
          status?: string
          subject_email?: string | null
          subject_name?: string | null
          subject_phone?: string | null
          submitted_at?: string | null
          template_key?: string | null
          template_version?: string | null
          updated_at?: string
          validated_document_path?: string | null
          validated_document_sha256?: string | null
          verification_code?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "contract_records_account_request_id_fkey"
            columns: ["account_request_id"]
            isOneToOne: false
            referencedRelation: "account_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_records_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "contract_records_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "contract_records_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      contract_signature_log: {
        Row: {
          contract_id: string
          created_at: string
          data_snapshot: NonNullable<Json>
          document_type: string
          generated_by: string
          id: string
          ip: string | null
          pdf_path: string
          sha256: string
          user_agent: string | null
          version: string
        }
        ComputedFields: never
        Insert: {
          contract_id: string
          created_at?: string
          data_snapshot: NonNullable<Json>
          document_type: string
          generated_by: string
          id?: string
          ip?: string | null
          pdf_path: string
          sha256: string
          user_agent?: string | null
          version: string
        }
        Update: {
          contract_id?: string
          created_at?: string
          data_snapshot?: NonNullable<Json>
          document_type?: string
          generated_by?: string
          id?: string
          ip?: string | null
          pdf_path?: string
          sha256?: string
          user_agent?: string | null
          version?: string
        }
        Relationships: [
          {
            foreignKeyName: "contract_signature_log_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "contract_records"
            referencedColumns: ["id"]
          },
        ]
      }
      contract_templates: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          is_active: boolean
          label: string
          mime_type: string
          source_file_name: string
          storage_path: string
          template_key: string
          version: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          is_active?: boolean
          label: string
          mime_type?: string
          source_file_name: string
          storage_path: string
          template_key: string
          version: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          is_active?: boolean
          label?: string
          mime_type?: string
          source_file_name?: string
          storage_path?: string
          template_key?: string
          version?: string
        }
        Relationships: []
      }
      conventions_foncieres: {
        Row: {
          caution_par_ha: number | null
          caution_totale: number | null
          code_dom: string | null
          code_parc: string | null
          code_sp: string | null
          created_at: string | null
          created_by: string | null
          date_debut: string | null
          date_fin: string | null
          date_signature: string | null
          domaine_id: string | null
          duree_ans: number | null
          fichier_convention_url: string | null
          id: string
          nombre_lots_agricapital: number
          notes: string | null
          parcelle_id: string | null
          part_agricapital_ha: number | null
          part_agricapital_pct: number | null
          part_proprietaire_ha: number | null
          part_proprietaire_pct: number | null
          proprietaire_id: string
          reference: string | null
          sous_prefecture_id: string | null
          statut: string | null
          surface_campagne_ha: number | null
          surface_totale_ha: number | null
          type_convention: string
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          caution_par_ha?: number | null
          caution_totale?: number | null
          code_dom?: string | null
          code_parc?: string | null
          code_sp?: string | null
          created_at?: string | null
          created_by?: string | null
          date_debut?: string | null
          date_fin?: string | null
          date_signature?: string | null
          domaine_id?: string | null
          duree_ans?: number | null
          fichier_convention_url?: string | null
          id?: string
          nombre_lots_agricapital?: number
          notes?: string | null
          parcelle_id?: string | null
          part_agricapital_ha?: number | null
          part_agricapital_pct?: number | null
          part_proprietaire_ha?: number | null
          part_proprietaire_pct?: number | null
          proprietaire_id: string
          reference?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          surface_campagne_ha?: number | null
          surface_totale_ha?: number | null
          type_convention?: string
          updated_at?: string | null
        }
        Update: {
          caution_par_ha?: number | null
          caution_totale?: number | null
          code_dom?: string | null
          code_parc?: string | null
          code_sp?: string | null
          created_at?: string | null
          created_by?: string | null
          date_debut?: string | null
          date_fin?: string | null
          date_signature?: string | null
          domaine_id?: string | null
          duree_ans?: number | null
          fichier_convention_url?: string | null
          id?: string
          nombre_lots_agricapital?: number
          notes?: string | null
          parcelle_id?: string | null
          part_agricapital_ha?: number | null
          part_agricapital_pct?: number | null
          part_proprietaire_ha?: number | null
          part_proprietaire_pct?: number | null
          proprietaire_id?: string
          reference?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          surface_campagne_ha?: number | null
          surface_totale_ha?: number | null
          type_convention?: string
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "conventions_foncieres_domaine_id_fkey"
            columns: ["domaine_id"]
            isOneToOne: false
            referencedRelation: "domaines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "conventions_foncieres_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "conventions_foncieres_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "conventions_foncieres_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "conventions_foncieres_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      cotitulaires_mandataires: {
        Row: {
          created_at: string | null
          date_naissance: string | null
          est_mandataire: boolean | null
          id: string
          lien_proprietaire: string | null
          lieu_naissance: string | null
          nom: string
          numero_piece: string | null
          prenoms: string | null
          proprietaire_id: string
          telephone: string | null
          type_piece: string | null
          updated_at: string | null
          whatsapp: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          date_naissance?: string | null
          est_mandataire?: boolean | null
          id?: string
          lien_proprietaire?: string | null
          lieu_naissance?: string | null
          nom: string
          numero_piece?: string | null
          prenoms?: string | null
          proprietaire_id: string
          telephone?: string | null
          type_piece?: string | null
          updated_at?: string | null
          whatsapp?: string | null
        }
        Update: {
          created_at?: string | null
          date_naissance?: string | null
          est_mandataire?: boolean | null
          id?: string
          lien_proprietaire?: string | null
          lieu_naissance?: string | null
          nom?: string
          numero_piece?: string | null
          prenoms?: string | null
          proprietaire_id?: string
          telephone?: string | null
          type_piece?: string | null
          updated_at?: string | null
          whatsapp?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "cotitulaires_mandataires_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cotitulaires_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
        ]
      }
      crm_parties: {
        Row: {
          adresse: string | null
          civilite: string | null
          created_at: string
          created_by: string | null
          denomination_sociale: string | null
          departement_id: string | null
          district_id: string | null
          email: string | null
          forme_juridique_code: string | null
          id: string
          metadata: NonNullable<Json>
          nature_organisation_code: string | null
          nom: string | null
          nom_complet: string | null
          nombre_membres: number | null
          numero_enregistrement: string | null
          prenoms: string | null
          region_id: string | null
          responsable_legal_nom: string | null
          responsable_legal_prenoms: string | null
          responsable_legal_telephone: string | null
          sous_prefecture_id: string | null
          telephone: string | null
          telephone_secondaire: string | null
          type_personne: string
          updated_at: string
          village_id: string | null
          whatsapp: string | null
        }
        ComputedFields: never
        Insert: {
          adresse?: string | null
          civilite?: string | null
          created_at?: string
          created_by?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          forme_juridique_code?: string | null
          id?: string
          metadata?: NonNullable<Json>
          nature_organisation_code?: string | null
          nom?: string | null
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          prenoms?: string | null
          region_id?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          sous_prefecture_id?: string | null
          telephone?: string | null
          telephone_secondaire?: string | null
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
        }
        Update: {
          adresse?: string | null
          civilite?: string | null
          created_at?: string
          created_by?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          forme_juridique_code?: string | null
          id?: string
          metadata?: NonNullable<Json>
          nature_organisation_code?: string | null
          nom?: string | null
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          prenoms?: string | null
          region_id?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          sous_prefecture_id?: string | null
          telephone?: string | null
          telephone_secondaire?: string | null
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
        }
        Relationships: []
      }
      crm_party_links: {
        Row: {
          id: string
          linked_at: string
          linked_by: string | null
          metadata: NonNullable<Json>
          module_code: string
          party_id: string
          record_id: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          linked_at?: string
          linked_by?: string | null
          metadata?: NonNullable<Json>
          module_code: string
          party_id: string
          record_id: string
        }
        Update: {
          id?: string
          linked_at?: string
          linked_by?: string | null
          metadata?: NonNullable<Json>
          module_code?: string
          party_id?: string
          record_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "crm_party_links_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_parties"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "crm_party_links_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_a"]
          },
          {
            foreignKeyName: "crm_party_links_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_b"]
          },
        ]
      }
      crm_party_relationships: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          metadata: NonNullable<Json>
          party_id: string
          related_party_id: string
          relationship_code: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          metadata?: NonNullable<Json>
          party_id: string
          related_party_id: string
          relationship_code: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          metadata?: NonNullable<Json>
          party_id?: string
          related_party_id?: string
          relationship_code?: string
        }
        Relationships: [
          {
            foreignKeyName: "crm_party_relationships_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_parties"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "crm_party_relationships_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_a"]
          },
          {
            foreignKeyName: "crm_party_relationships_party_id_fkey"
            columns: ["party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_b"]
          },
          {
            foreignKeyName: "crm_party_relationships_related_party_id_fkey"
            columns: ["related_party_id"]
            isOneToOne: false
            referencedRelation: "crm_parties"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "crm_party_relationships_related_party_id_fkey"
            columns: ["related_party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_a"]
          },
          {
            foreignKeyName: "crm_party_relationships_related_party_id_fkey"
            columns: ["related_party_id"]
            isOneToOne: false
            referencedRelation: "crm_party_duplicate_review"
            referencedColumns: ["party_id_b"]
          },
        ]
      }
      decision_access_grants: {
        Row: {
          created_at: string
          granted_by: string | null
          id: string
          permissions: string[]
          revoked_at: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          granted_by?: string | null
          id?: string
          permissions?: string[]
          revoked_at?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          granted_by?: string | null
          id?: string
          permissions?: string[]
          revoked_at?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      decision_approvals: {
        Row: {
          action: string
          actor_user_id: string
          created_at: string
          id: string
          metadata: NonNullable<Json>
          new_status: string | null
          previous_status: string | null
          proposal_id: string
          reason: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_user_id: string
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          new_status?: string | null
          previous_status?: string | null
          proposal_id: string
          reason?: string | null
        }
        Update: {
          action?: string
          actor_user_id?: string
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          new_status?: string | null
          previous_status?: string | null
          proposal_id?: string
          reason?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "decision_approvals_proposal_id_fkey"
            columns: ["proposal_id"]
            isOneToOne: false
            referencedRelation: "decision_proposals"
            referencedColumns: ["id"]
          },
        ]
      }
      decision_center_audit: {
        Row: {
          action: string
          actor_user_id: string | null
          after_state: Json | null
          before_state: Json | null
          created_at: string
          entity_id: string | null
          entity_type: string
          id: string
          reason: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_user_id?: string | null
          after_state?: Json | null
          before_state?: Json | null
          created_at?: string
          entity_id?: string | null
          entity_type: string
          id?: string
          reason?: string | null
        }
        Update: {
          action?: string
          actor_user_id?: string | null
          after_state?: Json | null
          before_state?: Json | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string
          id?: string
          reason?: string | null
        }
        Relationships: []
      }
      decision_center_settings: {
        Row: {
          description: string | null
          key: string
          updated_at: string
          updated_by: string | null
          value: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          description?: string | null
          key: string
          updated_at?: string
          updated_by?: string | null
          value?: NonNullable<Json>
        }
        Update: {
          description?: string | null
          key?: string
          updated_at?: string
          updated_by?: string | null
          value?: NonNullable<Json>
        }
        Relationships: []
      }
      decision_confidentiality_rules: {
        Row: {
          category: string
          hide_subject_from_subject: boolean
          require_reason: boolean
          updated_at: string
          updated_by: string | null
          visibility_scope: string
        }
        ComputedFields: never
        Insert: {
          category: string
          hide_subject_from_subject?: boolean
          require_reason?: boolean
          updated_at?: string
          updated_by?: string | null
          visibility_scope: string
        }
        Update: {
          category?: string
          hide_subject_from_subject?: boolean
          require_reason?: boolean
          updated_at?: string
          updated_by?: string | null
          visibility_scope?: string
        }
        Relationships: []
      }
      decision_financing_sources: {
        Row: {
          created_at: string
          currency: string
          effective_annual_rate: number | null
          fees: number
          id: string
          insurance_monthly: number
          is_active: boolean
          nominal_annual_rate: number
          notes: string | null
          observed_at: string
          product_name: string
          provider_name: string
          source_reference: string | null
          source_url: string | null
          updated_at: string
          valid_until: string | null
          verified_by: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          currency?: string
          effective_annual_rate?: number | null
          fees?: number
          id?: string
          insurance_monthly?: number
          is_active?: boolean
          nominal_annual_rate: number
          notes?: string | null
          observed_at?: string
          product_name: string
          provider_name: string
          source_reference?: string | null
          source_url?: string | null
          updated_at?: string
          valid_until?: string | null
          verified_by?: string | null
        }
        Update: {
          created_at?: string
          currency?: string
          effective_annual_rate?: number | null
          fees?: number
          id?: string
          insurance_monthly?: number
          is_active?: boolean
          nominal_annual_rate?: number
          notes?: string | null
          observed_at?: string
          product_name?: string
          provider_name?: string
          source_reference?: string | null
          source_url?: string | null
          updated_at?: string
          valid_until?: string | null
          verified_by?: string | null
        }
        Relationships: []
      }
      decision_proposal_versions: {
        Row: {
          change_reason: string | null
          changed_by: string
          created_at: string
          id: string
          proposal_id: string
          snapshot: NonNullable<Json>
          version_number: number
        }
        ComputedFields: never
        Insert: {
          change_reason?: string | null
          changed_by: string
          created_at?: string
          id?: string
          proposal_id: string
          snapshot: NonNullable<Json>
          version_number: number
        }
        Update: {
          change_reason?: string | null
          changed_by?: string
          created_at?: string
          id?: string
          proposal_id?: string
          snapshot?: NonNullable<Json>
          version_number?: number
        }
        Relationships: [
          {
            foreignKeyName: "decision_proposal_versions_proposal_id_fkey"
            columns: ["proposal_id"]
            isOneToOne: false
            referencedRelation: "decision_proposals"
            referencedColumns: ["id"]
          },
        ]
      }
      decision_proposals: {
        Row: {
          amount: number | null
          assumptions: NonNullable<Json>
          category: string
          confidence: number | null
          created_at: string
          created_by: string
          decided_at: string | null
          decided_by: string | null
          decision_reason: string | null
          deleted_at: string | null
          department_scope: string | null
          district_scope_id: string | null
          due_at: string | null
          executed_at: string | null
          id: string
          options: NonNullable<Json>
          outcome: Json | null
          priority: string
          proposed_action: string
          rationale: string
          region_scope_id: string | null
          responsible_profile_id: string | null
          risks: NonNullable<Json>
          source_modules: string[]
          source_period_end: string | null
          source_period_start: string | null
          source_snapshot: NonNullable<Json>
          status: string
          subject_user_id: string | null
          summary: string
          target_role_code: string | null
          target_user_id: string | null
          team_scope_id: string | null
          title: string
          updated_at: string
          updated_by: string | null
          visibility_scope: string
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          assumptions?: NonNullable<Json>
          category: string
          confidence?: number | null
          created_at?: string
          created_by: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          deleted_at?: string | null
          department_scope?: string | null
          district_scope_id?: string | null
          due_at?: string | null
          executed_at?: string | null
          id?: string
          options?: NonNullable<Json>
          outcome?: Json | null
          priority?: string
          proposed_action?: string
          rationale?: string
          region_scope_id?: string | null
          responsible_profile_id?: string | null
          risks?: NonNullable<Json>
          source_modules?: string[]
          source_period_end?: string | null
          source_period_start?: string | null
          source_snapshot?: NonNullable<Json>
          status?: string
          subject_user_id?: string | null
          summary?: string
          target_role_code?: string | null
          target_user_id?: string | null
          team_scope_id?: string | null
          title: string
          updated_at?: string
          updated_by?: string | null
          visibility_scope?: string
        }
        Update: {
          amount?: number | null
          assumptions?: NonNullable<Json>
          category?: string
          confidence?: number | null
          created_at?: string
          created_by?: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          deleted_at?: string | null
          department_scope?: string | null
          district_scope_id?: string | null
          due_at?: string | null
          executed_at?: string | null
          id?: string
          options?: NonNullable<Json>
          outcome?: Json | null
          priority?: string
          proposed_action?: string
          rationale?: string
          region_scope_id?: string | null
          responsible_profile_id?: string | null
          risks?: NonNullable<Json>
          source_modules?: string[]
          source_period_end?: string | null
          source_period_start?: string | null
          source_snapshot?: NonNullable<Json>
          status?: string
          subject_user_id?: string | null
          summary?: string
          target_role_code?: string | null
          target_user_id?: string | null
          team_scope_id?: string | null
          title?: string
          updated_at?: string
          updated_by?: string | null
          visibility_scope?: string
        }
        Relationships: [
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "decision_proposals_responsible_profile_id_fkey"
            columns: ["responsible_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      decision_scenarios: {
        Row: {
          assumptions: NonNullable<Json>
          created_at: string
          created_by: string
          id: string
          inputs: NonNullable<Json>
          results: NonNullable<Json>
          risk_notes: NonNullable<Json>
          scenario_type: string
          source_snapshot: NonNullable<Json>
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assumptions?: NonNullable<Json>
          created_at?: string
          created_by: string
          id?: string
          inputs?: NonNullable<Json>
          results?: NonNullable<Json>
          risk_notes?: NonNullable<Json>
          scenario_type: string
          source_snapshot?: NonNullable<Json>
          title: string
          updated_at?: string
        }
        Update: {
          assumptions?: NonNullable<Json>
          created_at?: string
          created_by?: string
          id?: string
          inputs?: NonNullable<Json>
          results?: NonNullable<Json>
          risk_notes?: NonNullable<Json>
          scenario_type?: string
          source_snapshot?: NonNullable<Json>
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      departements: {
        Row: {
          code: string | null
          created_at: string | null
          est_actif: boolean | null
          id: string
          nom: string
          region_id: string | null
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom: string
          region_id?: string | null
        }
        Update: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom?: string
          region_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "departements_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "departements_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
        ]
      }
      departements_entreprise: {
        Row: {
          actif: boolean
          code: string
          created_at: string
          id: string
          nom: string
          ordre: number
          requiert_couverture: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          code: string
          created_at?: string
          id: string
          nom: string
          ordre?: number
          requiert_couverture?: boolean
          updated_at?: string
        }
        Update: {
          actif?: boolean
          code?: string
          created_at?: string
          id?: string
          nom?: string
          ordre?: number
          requiert_couverture?: boolean
          updated_at?: string
        }
        Relationships: []
      }
      department_budgets: {
        Row: {
          activity_name: string | null
          actual_amount: number
          actual_revenue: number
          approved_at: string | null
          approved_by: string | null
          budget_initial: number
          budget_revised: number
          category: string
          committed_amount: number
          created_at: string
          created_by: string
          department: string
          description: string | null
          forecast_amount: number
          id: string
          justification: string | null
          last_reviewed_at: string | null
          period_end: string | null
          period_start: string | null
          plan_id: string
          project_name: string | null
          revenue_forecast: number
          risk_level: string
          scenario_name: string
          status: string
          team_id: string | null
          updated_at: string
          variance_reason: string | null
        }
        ComputedFields: never
        Insert: {
          activity_name?: string | null
          actual_amount?: number
          actual_revenue?: number
          approved_at?: string | null
          approved_by?: string | null
          budget_initial?: number
          budget_revised?: number
          category: string
          committed_amount?: number
          created_at?: string
          created_by?: string
          department: string
          description?: string | null
          forecast_amount?: number
          id?: string
          justification?: string | null
          last_reviewed_at?: string | null
          period_end?: string | null
          period_start?: string | null
          plan_id: string
          project_name?: string | null
          revenue_forecast?: number
          risk_level?: string
          scenario_name?: string
          status?: string
          team_id?: string | null
          updated_at?: string
          variance_reason?: string | null
        }
        Update: {
          activity_name?: string | null
          actual_amount?: number
          actual_revenue?: number
          approved_at?: string | null
          approved_by?: string | null
          budget_initial?: number
          budget_revised?: number
          category?: string
          committed_amount?: number
          created_at?: string
          created_by?: string
          department?: string
          description?: string | null
          forecast_amount?: number
          id?: string
          justification?: string | null
          last_reviewed_at?: string | null
          period_end?: string | null
          period_start?: string | null
          plan_id?: string
          project_name?: string | null
          revenue_forecast?: number
          risk_level?: string
          scenario_name?: string
          status?: string
          team_id?: string | null
          updated_at?: string
          variance_reason?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "department_budgets_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "strategic_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      districts: {
        Row: {
          code: string | null
          created_at: string | null
          est_actif: boolean | null
          id: string
          nom: string
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom: string
        }
        Update: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom?: string
        }
        Relationships: []
      }
      document_share_access_events: {
        Row: {
          event_type: string
          id: number
          metadata: NonNullable<Json>
          occurred_at: string
          recipient_email: string
          share_id: string
        }
        ComputedFields: never
        Insert: {
          event_type: string
          id?: never
          metadata?: NonNullable<Json>
          occurred_at?: string
          recipient_email: string
          share_id: string
        }
        Update: {
          event_type?: string
          id?: never
          metadata?: NonNullable<Json>
          occurred_at?: string
          recipient_email?: string
          share_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "document_share_access_events_share_id_fkey"
            columns: ["share_id"]
            isOneToOne: false
            referencedRelation: "document_share_links"
            referencedColumns: ["id"]
          },
        ]
      }
      document_share_links: {
        Row: {
          contract_id: string | null
          created_at: string
          created_by: string | null
          expires_at: string | null
          id: string
          label: string
          otp_attempts: number
          otp_expires_at: string | null
          otp_hash: string | null
          otp_verified_at: string | null
          revoked_at: string | null
          storage_bucket: string
          storage_path: string
          token_hash: string
        }
        ComputedFields: never
        Insert: {
          contract_id?: string | null
          created_at?: string
          created_by?: string | null
          expires_at?: string | null
          id?: string
          label: string
          otp_attempts?: number
          otp_expires_at?: string | null
          otp_hash?: string | null
          otp_verified_at?: string | null
          revoked_at?: string | null
          storage_bucket: string
          storage_path: string
          token_hash: string
        }
        Update: {
          contract_id?: string | null
          created_at?: string
          created_by?: string | null
          expires_at?: string | null
          id?: string
          label?: string
          otp_attempts?: number
          otp_expires_at?: string | null
          otp_hash?: string | null
          otp_verified_at?: string | null
          revoked_at?: string | null
          storage_bucket?: string
          storage_path?: string
          token_hash?: string
        }
        Relationships: [
          {
            foreignKeyName: "document_share_links_contract_id_fkey"
            columns: ["contract_id"]
            isOneToOne: false
            referencedRelation: "contract_records"
            referencedColumns: ["id"]
          },
        ]
      }
      document_share_recipients: {
        Row: {
          created_at: string
          email: string
          id: string
          share_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          id?: string
          share_id: string
        }
        Update: {
          created_at?: string
          email?: string
          id?: string
          share_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "document_share_recipients_share_id_fkey"
            columns: ["share_id"]
            isOneToOne: false
            referencedRelation: "document_share_links"
            referencedColumns: ["id"]
          },
        ]
      }
      documents_acquisition: {
        Row: {
          acquisition_id: string | null
          categorie: string | null
          client_id: string | null
          code_document: string | null
          created_at: string | null
          fichier_url: string
          id: string
          metadata: NonNullable<Json>
          obligatoire: boolean
          observations: string | null
          source_contractuelle: string | null
          statut: string | null
          type_document: string
          updated_at: string | null
          uploaded_by: string | null
          validated_at: string | null
          validated_by: string | null
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          categorie?: string | null
          client_id?: string | null
          code_document?: string | null
          created_at?: string | null
          fichier_url: string
          id?: string
          metadata?: NonNullable<Json>
          obligatoire?: boolean
          observations?: string | null
          source_contractuelle?: string | null
          statut?: string | null
          type_document: string
          updated_at?: string | null
          uploaded_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
        }
        Update: {
          acquisition_id?: string | null
          categorie?: string | null
          client_id?: string | null
          code_document?: string | null
          created_at?: string | null
          fichier_url?: string
          id?: string
          metadata?: NonNullable<Json>
          obligatoire?: boolean
          observations?: string | null
          source_contractuelle?: string | null
          statut?: string | null
          type_document?: string
          updated_at?: string | null
          uploaded_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "documents_acquisition_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "documents_acquisition_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "documents_acquisition_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "documents_acquisition_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      documents_convention: {
        Row: {
          created_at: string | null
          designation: string
          fichier_url: string | null
          id: string
          notes: string | null
          parcelle_id: string | null
          proprietaire_id: string | null
          statut: string | null
          type_document: string
          updated_at: string | null
          uploaded_by: string | null
          validated_at: string | null
          validated_by: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          designation: string
          fichier_url?: string | null
          id?: string
          notes?: string | null
          parcelle_id?: string | null
          proprietaire_id?: string | null
          statut?: string | null
          type_document: string
          updated_at?: string | null
          uploaded_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
        }
        Update: {
          created_at?: string | null
          designation?: string
          fichier_url?: string | null
          id?: string
          notes?: string | null
          parcelle_id?: string | null
          proprietaire_id?: string | null
          statut?: string | null
          type_document?: string
          updated_at?: string | null
          uploaded_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "documents_convention_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "documents_convention_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
        ]
      }
      domaines: {
        Row: {
          code_dom: string
          created_at: string | null
          created_by: string | null
          description: string | null
          id: string
          nom: string
          sous_prefecture_id: string | null
          updated_at: string | null
          village: string | null
        }
        ComputedFields: never
        Insert: {
          code_dom: string
          created_at?: string | null
          created_by?: string | null
          description?: string | null
          id?: string
          nom: string
          sous_prefecture_id?: string | null
          updated_at?: string | null
          village?: string | null
        }
        Update: {
          code_dom?: string
          created_at?: string | null
          created_by?: string | null
          description?: string | null
          id?: string
          nom?: string
          sous_prefecture_id?: string | null
          updated_at?: string | null
          village?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "domaines_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "domaines_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      equipe_membres: {
        Row: {
          created_at: string
          created_by: string | null
          equipe_id: string
          id: string
          profile_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          equipe_id: string
          id?: string
          profile_id: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          equipe_id?: string
          id?: string
          profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "equipe_membres_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipe_membres_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      equipes: {
        Row: {
          actif: boolean | null
          created_at: string | null
          district_id: string | null
          id: string
          nom: string
          photo_url: string | null
          region_id: string | null
          responsable_id: string | null
          superviseur_id: string | null
          type_equipe: string | null
          updated_at: string | null
          zone_couverture: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          created_at?: string | null
          district_id?: string | null
          id?: string
          nom: string
          photo_url?: string | null
          region_id?: string | null
          responsable_id?: string | null
          superviseur_id?: string | null
          type_equipe?: string | null
          updated_at?: string | null
          zone_couverture?: string | null
        }
        Update: {
          actif?: boolean | null
          created_at?: string | null
          district_id?: string | null
          id?: string
          nom?: string
          photo_url?: string | null
          region_id?: string | null
          responsable_id?: string | null
          superviseur_id?: string | null
          type_equipe?: string | null
          updated_at?: string | null
          zone_couverture?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "equipes_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipes_responsable_id_fkey"
            columns: ["responsable_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "equipes_superviseur_id_fkey"
            columns: ["superviseur_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_associate_transactions: {
        Row: {
          associate_id: string
          contribution_description: string | null
          contribution_status: string
          created_at: string
          estimated_value: number | null
          id: string
          movement_type: string
          notes: string | null
          project_reference: string | null
          proof_name: string | null
          proof_path: string | null
          transaction_id: string | null
        }
        ComputedFields: never
        Insert: {
          associate_id: string
          contribution_description?: string | null
          contribution_status?: string
          created_at?: string
          estimated_value?: number | null
          id?: string
          movement_type: string
          notes?: string | null
          project_reference?: string | null
          proof_name?: string | null
          proof_path?: string | null
          transaction_id?: string | null
        }
        Update: {
          associate_id?: string
          contribution_description?: string | null
          contribution_status?: string
          created_at?: string
          estimated_value?: number | null
          id?: string
          movement_type?: string
          notes?: string | null
          project_reference?: string | null
          proof_name?: string | null
          proof_path?: string | null
          transaction_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "finance_associate_transactions_associate_id_fkey"
            columns: ["associate_id"]
            isOneToOne: false
            referencedRelation: "finance_associates"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_associate_transactions_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: true
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_associates: {
        Row: {
          active: boolean
          created_at: string
          full_name: string
          id: string
          latitude: number | null
          longitude: number | null
          notes: string | null
          profile_id: string | null
          role_label: string
          superficie_beneficiaire_ha: number | null
          telephone: string | null
          telephone_indicatif: string | null
          telephone_local: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          full_name: string
          id?: string
          latitude?: number | null
          longitude?: number | null
          notes?: string | null
          profile_id?: string | null
          role_label?: string
          superficie_beneficiaire_ha?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          updated_at?: string
        }
        Update: {
          active?: boolean
          created_at?: string
          full_name?: string
          id?: string
          latitude?: number | null
          longitude?: number | null
          notes?: string | null
          profile_id?: string | null
          role_label?: string
          superficie_beneficiaire_ha?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_associates_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_expense_payments: {
        Row: {
          amount: number
          created_at: string
          created_by: string | null
          expense_id: string
          fee_amount: number
          fee_applied: boolean
          fee_rate: number
          gross_amount: number
          id: string
          idempotency_key: string | null
          paid_at: string
          payment_method: string | null
          proof_name: string | null
          proof_path: string | null
          status: string
          transaction_id: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          created_by?: string | null
          expense_id: string
          fee_amount?: number
          fee_applied?: boolean
          fee_rate?: number
          gross_amount?: number
          id?: string
          idempotency_key?: string | null
          paid_at?: string
          payment_method?: string | null
          proof_name?: string | null
          proof_path?: string | null
          status?: string
          transaction_id: string
        }
        Update: {
          amount?: number
          created_at?: string
          created_by?: string | null
          expense_id?: string
          fee_amount?: number
          fee_applied?: boolean
          fee_rate?: number
          gross_amount?: number
          id?: string
          idempotency_key?: string | null
          paid_at?: string
          payment_method?: string | null
          proof_name?: string | null
          proof_path?: string | null
          status?: string
          transaction_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_expense_payments_expense_id_fkey"
            columns: ["expense_id"]
            isOneToOne: false
            referencedRelation: "finance_expenses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_payments_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: true
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_expense_request_approvals: {
        Row: {
          approver_user_id: string | null
          assigned_approver_profile_id: string | null
          assigned_approver_user_id: string | null
          comment: string | null
          created_at: string
          cycle: number
          decided_at: string | null
          department: string | null
          id: string
          request_id: string
          role_code: string
          scope_snapshot: NonNullable<Json>
          stage: number
          status: string
          step_label: string | null
          step_type: string
        }
        ComputedFields: never
        Insert: {
          approver_user_id?: string | null
          assigned_approver_profile_id?: string | null
          assigned_approver_user_id?: string | null
          comment?: string | null
          created_at?: string
          cycle?: number
          decided_at?: string | null
          department?: string | null
          id?: string
          request_id: string
          role_code: string
          scope_snapshot?: NonNullable<Json>
          stage: number
          status?: string
          step_label?: string | null
          step_type?: string
        }
        Update: {
          approver_user_id?: string | null
          assigned_approver_profile_id?: string | null
          assigned_approver_user_id?: string | null
          comment?: string | null
          created_at?: string
          cycle?: number
          decided_at?: string | null
          department?: string | null
          id?: string
          request_id?: string
          role_code?: string
          scope_snapshot?: NonNullable<Json>
          stage?: number
          status?: string
          step_label?: string | null
          step_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_expense_request_approvals_request_id_fkey"
            columns: ["request_id"]
            isOneToOne: false
            referencedRelation: "finance_expense_requests"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_expense_requests: {
        Row: {
          accounting_expense_id: string | null
          accounting_transaction_id: string | null
          amount: number
          beneficiary: string | null
          beneficiary_profile_id: string | null
          category: string
          client_id: string | null
          created_at: string
          current_approver_profile_id: string | null
          current_approver_user_id: string | null
          current_stage: number
          decided_at: string | null
          department: string | null
          description: string
          expense_date: string
          fee_amount: number
          fee_applied: boolean
          gross_amount: number
          id: string
          is_direct_cost: boolean
          payment_method: string
          plantation_id: string | null
          proof_mime_types: NonNullable<Json>
          proof_names: NonNullable<Json>
          proof_paths: NonNullable<Json>
          reference: string | null
          rejection_comment: string | null
          requester_district_id: string | null
          requester_profile_id: string | null
          requester_region_id: string | null
          requester_role_code: string | null
          requester_team_id: string | null
          requester_user_id: string
          status: string
          submitted_at: string
          updated_at: string
          workflow_cycle: number
          workflow_snapshot: NonNullable<Json>
          workflow_step_count: number
        }
        ComputedFields: never
        Insert: {
          accounting_expense_id?: string | null
          accounting_transaction_id?: string | null
          amount: number
          beneficiary?: string | null
          beneficiary_profile_id?: string | null
          category: string
          client_id?: string | null
          created_at?: string
          current_approver_profile_id?: string | null
          current_approver_user_id?: string | null
          current_stage?: number
          decided_at?: string | null
          department?: string | null
          description: string
          expense_date?: string
          fee_amount?: number
          fee_applied?: boolean
          gross_amount?: number
          id?: string
          is_direct_cost?: boolean
          payment_method?: string
          plantation_id?: string | null
          proof_mime_types?: NonNullable<Json>
          proof_names?: NonNullable<Json>
          proof_paths?: NonNullable<Json>
          reference?: string | null
          rejection_comment?: string | null
          requester_district_id?: string | null
          requester_profile_id?: string | null
          requester_region_id?: string | null
          requester_role_code?: string | null
          requester_team_id?: string | null
          requester_user_id: string
          status?: string
          submitted_at?: string
          updated_at?: string
          workflow_cycle?: number
          workflow_snapshot?: NonNullable<Json>
          workflow_step_count?: number
        }
        Update: {
          accounting_expense_id?: string | null
          accounting_transaction_id?: string | null
          amount?: number
          beneficiary?: string | null
          beneficiary_profile_id?: string | null
          category?: string
          client_id?: string | null
          created_at?: string
          current_approver_profile_id?: string | null
          current_approver_user_id?: string | null
          current_stage?: number
          decided_at?: string | null
          department?: string | null
          description?: string
          expense_date?: string
          fee_amount?: number
          fee_applied?: boolean
          gross_amount?: number
          id?: string
          is_direct_cost?: boolean
          payment_method?: string
          plantation_id?: string | null
          proof_mime_types?: NonNullable<Json>
          proof_names?: NonNullable<Json>
          proof_paths?: NonNullable<Json>
          reference?: string | null
          rejection_comment?: string | null
          requester_district_id?: string | null
          requester_profile_id?: string | null
          requester_region_id?: string | null
          requester_role_code?: string | null
          requester_team_id?: string | null
          requester_user_id?: string
          status?: string
          submitted_at?: string
          updated_at?: string
          workflow_cycle?: number
          workflow_snapshot?: NonNullable<Json>
          workflow_step_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "finance_expense_requests_accounting_expense_id_fkey"
            columns: ["accounting_expense_id"]
            isOneToOne: false
            referencedRelation: "finance_expenses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_accounting_transaction_id_fkey"
            columns: ["accounting_transaction_id"]
            isOneToOne: false
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expense_requests_requester_profile_id_fkey"
            columns: ["requester_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_expenses: {
        Row: {
          beneficiary_name: string | null
          beneficiary_phone: string | null
          client_id: string | null
          created_at: string
          description: string | null
          due_date: string | null
          expense_category: string
          expense_date: string
          id: string
          is_direct_cost: boolean
          notes: string | null
          paid_amount: number
          payment_method: string | null
          plantation_id: string | null
          profile_id: string | null
          proof_mime_type: string | null
          proof_name: string | null
          proof_path: string | null
          reference: string | null
          status: string
          supplier_name: string | null
          total_amount: number
          transaction_id: string | null
        }
        ComputedFields: never
        Insert: {
          beneficiary_name?: string | null
          beneficiary_phone?: string | null
          client_id?: string | null
          created_at?: string
          description?: string | null
          due_date?: string | null
          expense_category: string
          expense_date?: string
          id?: string
          is_direct_cost?: boolean
          notes?: string | null
          paid_amount?: number
          payment_method?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          proof_mime_type?: string | null
          proof_name?: string | null
          proof_path?: string | null
          reference?: string | null
          status?: string
          supplier_name?: string | null
          total_amount?: number
          transaction_id?: string | null
        }
        Update: {
          beneficiary_name?: string | null
          beneficiary_phone?: string | null
          client_id?: string | null
          created_at?: string
          description?: string | null
          due_date?: string | null
          expense_category?: string
          expense_date?: string
          id?: string
          is_direct_cost?: boolean
          notes?: string | null
          paid_amount?: number
          payment_method?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          proof_mime_type?: string | null
          proof_name?: string | null
          proof_path?: string | null
          reference?: string | null
          status?: string
          supplier_name?: string | null
          total_amount?: number
          transaction_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "finance_expenses_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "finance_expenses_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "finance_expenses_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_expenses_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_expenses_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: true
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_historical_import_batches: {
        Row: {
          created_at: string
          created_by_profile_id: string | null
          excluded_rows: number
          finalized_at: string | null
          id: string
          notes: string | null
          review_rows: number
          source_filename: string
          source_reference: string | null
          source_rows: number
          staged_rows: number
          status: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_profile_id?: string | null
          excluded_rows?: number
          finalized_at?: string | null
          id?: string
          notes?: string | null
          review_rows?: number
          source_filename: string
          source_reference?: string | null
          source_rows?: number
          staged_rows?: number
          status?: string
        }
        Update: {
          created_at?: string
          created_by_profile_id?: string | null
          excluded_rows?: number
          finalized_at?: string | null
          id?: string
          notes?: string | null
          review_rows?: number
          source_filename?: string
          source_reference?: string | null
          source_rows?: number
          staged_rows?: number
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_historical_import_batches_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_historical_ledger: {
        Row: {
          accounting_class: string
          actor_name: string | null
          affects_cash: boolean
          amount: number
          associate_id: string | null
          batch_id: string
          cash_direction: string | null
          category: string | null
          created_at: string
          created_by_profile_id: string | null
          description: string | null
          id: string
          matched_transaction_id: string | null
          operation_date: string | null
          operation_type: string
          original_payload: NonNullable<Json>
          review_note: string | null
          review_status: string
          source_key: string
          source_row_number: number
          source_sheet: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          accounting_class?: string
          actor_name?: string | null
          affects_cash?: boolean
          amount: number
          associate_id?: string | null
          batch_id: string
          cash_direction?: string | null
          category?: string | null
          created_at?: string
          created_by_profile_id?: string | null
          description?: string | null
          id?: string
          matched_transaction_id?: string | null
          operation_date?: string | null
          operation_type: string
          original_payload?: NonNullable<Json>
          review_note?: string | null
          review_status?: string
          source_key: string
          source_row_number: number
          source_sheet: string
          updated_at?: string
        }
        Update: {
          accounting_class?: string
          actor_name?: string | null
          affects_cash?: boolean
          amount?: number
          associate_id?: string | null
          batch_id?: string
          cash_direction?: string | null
          category?: string | null
          created_at?: string
          created_by_profile_id?: string | null
          description?: string | null
          id?: string
          matched_transaction_id?: string | null
          operation_date?: string | null
          operation_type?: string
          original_payload?: NonNullable<Json>
          review_note?: string | null
          review_status?: string
          source_key?: string
          source_row_number?: number
          source_sheet?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_historical_ledger_associate_id_fkey"
            columns: ["associate_id"]
            isOneToOne: false
            referencedRelation: "finance_associates"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_batch_id_fkey"
            columns: ["batch_id"]
            isOneToOne: false
            referencedRelation: "finance_historical_import_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_historical_ledger_matched_transaction_id_fkey"
            columns: ["matched_transaction_id"]
            isOneToOne: false
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_payout_audit_events: {
        Row: {
          actor_id: string | null
          created_at: string
          details: NonNullable<Json>
          event_type: string
          from_status: string | null
          id: string
          payout_id: string
          to_status: string | null
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
          event_type: string
          from_status?: string | null
          id?: string
          payout_id: string
          to_status?: string | null
        }
        Update: {
          actor_id?: string | null
          created_at?: string
          details?: NonNullable<Json>
          event_type?: string
          from_status?: string | null
          id?: string
          payout_id?: string
          to_status?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "finance_payout_audit_events_payout_id_fkey"
            columns: ["payout_id"]
            isOneToOne: false
            referencedRelation: "finance_payouts"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_payout_batches: {
        Row: {
          approved_at: string | null
          approved_by: string | null
          created_at: string
          created_by: string | null
          currency: string
          id: string
          metadata: NonNullable<Json>
          payout_count: number
          reference: string
          status: string
          total_amount: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          metadata?: NonNullable<Json>
          payout_count?: number
          reference?: string
          status?: string
          total_amount?: number
          updated_at?: string
        }
        Update: {
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          metadata?: NonNullable<Json>
          payout_count?: number
          reference?: string
          status?: string
          total_amount?: number
          updated_at?: string
        }
        Relationships: []
      }
      finance_payout_beneficiaries: {
        Row: {
          active: boolean
          beneficiary_type: string
          created_at: string
          created_by: string | null
          display_name: string
          email: string | null
          first_names: string | null
          id: string
          last_name: string | null
          notes: string | null
          phone: string | null
          profile_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          beneficiary_type?: string
          created_at?: string
          created_by?: string | null
          display_name: string
          email?: string | null
          first_names?: string | null
          id?: string
          last_name?: string | null
          notes?: string | null
          phone?: string | null
          profile_id?: string | null
          updated_at?: string
        }
        Update: {
          active?: boolean
          beneficiary_type?: string
          created_at?: string
          created_by?: string | null
          display_name?: string
          email?: string | null
          first_names?: string | null
          id?: string
          last_name?: string | null
          notes?: string | null
          phone?: string | null
          profile_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payout_beneficiaries_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_payout_sms_templates: {
        Row: {
          active: boolean
          category: string
          content: string
          created_at: string
          id: string
          max_characters: number
          name: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          category: string
          content: string
          created_at?: string
          id?: string
          max_characters?: number
          name: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          active?: boolean
          category?: string
          content?: string
          created_at?: string
          id?: string
          max_characters?: number
          name?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      finance_payouts: {
        Row: {
          amount: number
          approved_at: string | null
          approved_by: string | null
          batch_id: string | null
          beneficiary_id: string
          cancelled_at: string | null
          category: string
          created_at: string
          created_by: string | null
          currency: string
          failure_reason: string | null
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          notification_error: string | null
          notification_status: string
          paid_at: string | null
          payment_method: string
          processed_at: string | null
          profile_id: string | null
          provider_code: string
          provider_fee: number
          provider_reference: string | null
          provider_transaction_id: string | null
          reason: string
          reference: string
          source_id: string | null
          source_kind: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          approved_at?: string | null
          approved_by?: string | null
          batch_id?: string | null
          beneficiary_id: string
          cancelled_at?: string | null
          category: string
          created_at?: string
          created_by?: string | null
          currency?: string
          failure_reason?: string | null
          id?: string
          idempotency_key?: string
          metadata?: NonNullable<Json>
          notification_error?: string | null
          notification_status?: string
          paid_at?: string | null
          payment_method?: string
          processed_at?: string | null
          profile_id?: string | null
          provider_code?: string
          provider_fee?: number
          provider_reference?: string | null
          provider_transaction_id?: string | null
          reason: string
          reference?: string
          source_id?: string | null
          source_kind?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          amount?: number
          approved_at?: string | null
          approved_by?: string | null
          batch_id?: string | null
          beneficiary_id?: string
          cancelled_at?: string | null
          category?: string
          created_at?: string
          created_by?: string | null
          currency?: string
          failure_reason?: string | null
          id?: string
          idempotency_key?: string
          metadata?: NonNullable<Json>
          notification_error?: string | null
          notification_status?: string
          paid_at?: string | null
          payment_method?: string
          processed_at?: string | null
          profile_id?: string | null
          provider_code?: string
          provider_fee?: number
          provider_reference?: string | null
          provider_transaction_id?: string | null
          reason?: string
          reference?: string
          source_id?: string | null
          source_kind?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_payouts_batch_id_fkey"
            columns: ["batch_id"]
            isOneToOne: false
            referencedRelation: "finance_payout_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_beneficiary_id_fkey"
            columns: ["beneficiary_id"]
            isOneToOne: false
            referencedRelation: "finance_payout_beneficiaries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payouts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_payroll_items: {
        Row: {
          base_salary: number
          bonuses: number
          commissions: number
          created_at: string
          deductions: number
          id: string
          net_salary: number | null
          payroll_run_id: string
          profile_id: string
          status: string
          transaction_id: string | null
        }
        ComputedFields: never
        Insert: {
          base_salary?: number
          bonuses?: number
          commissions?: number
          created_at?: string
          deductions?: number
          id?: string
          net_salary?: never
          payroll_run_id: string
          profile_id: string
          status?: string
          transaction_id?: string | null
        }
        Update: {
          base_salary?: number
          bonuses?: number
          commissions?: number
          created_at?: string
          deductions?: number
          id?: string
          net_salary?: never
          payroll_run_id?: string
          profile_id?: string
          status?: string
          transaction_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "finance_payroll_items_payroll_run_id_fkey"
            columns: ["payroll_run_id"]
            isOneToOne: false
            referencedRelation: "finance_payroll_runs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_payroll_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_payroll_items_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: true
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_payroll_runs: {
        Row: {
          created_by: string | null
          generated_at: string
          id: string
          notes: string | null
          paid_at: string | null
          payment_method: string | null
          payment_proof_url: string | null
          payment_reference: string | null
          period_end: string
          period_start: string
          status: string
          validated_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_by?: string | null
          generated_at?: string
          id?: string
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payment_proof_url?: string | null
          payment_reference?: string | null
          period_end: string
          period_start: string
          status?: string
          validated_at?: string | null
        }
        Update: {
          created_by?: string | null
          generated_at?: string
          id?: string
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payment_proof_url?: string | null
          payment_reference?: string | null
          period_end?: string
          period_start?: string
          status?: string
          validated_at?: string | null
        }
        Relationships: []
      }
      finance_personal_budget_allocations: {
        Row: {
          accepted_at: string | null
          allocated_by: string
          amount: number
          beneficiary_profile_id: string
          created_at: string
          id: string
          period_end: string | null
          period_start: string
          reason: string
          status: string
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          allocated_by?: string
          amount: number
          beneficiary_profile_id: string
          created_at?: string
          id?: string
          period_end?: string | null
          period_start?: string
          reason: string
          status?: string
        }
        Update: {
          accepted_at?: string | null
          allocated_by?: string
          amount?: number
          beneficiary_profile_id?: string
          created_at?: string
          id?: string
          period_end?: string | null
          period_start?: string
          reason?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_allocations_beneficiary_profile_id_fkey"
            columns: ["beneficiary_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_personal_budget_transfers: {
        Row: {
          amount: number
          created_at: string
          decided_at: string | null
          id: string
          payment_method: string
          proof_path: string | null
          reason: string
          recipient_profile_id: string
          sender_profile_id: string
          status: string
          transaction_reference: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          decided_at?: string | null
          id?: string
          payment_method?: string
          proof_path?: string | null
          reason: string
          recipient_profile_id: string
          sender_profile_id: string
          status?: string
          transaction_reference?: string | null
        }
        Update: {
          amount?: number
          created_at?: string
          decided_at?: string | null
          id?: string
          payment_method?: string
          proof_path?: string | null
          reason?: string
          recipient_profile_id?: string
          sender_profile_id?: string
          status?: string
          transaction_reference?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_personal_budget_transfers_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_salary_profiles: {
        Row: {
          active: boolean
          base_salary: number
          created_at: string
          effective_from: string
          id: string
          notes: string | null
          pay_day: number
          profile_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          base_salary?: number
          created_at?: string
          effective_from?: string
          id?: string
          notes?: string | null
          pay_day?: number
          profile_id: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          base_salary?: number
          created_at?: string
          effective_from?: string
          id?: string
          notes?: string | null
          pay_day?: number
          profile_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_salary_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      finance_transaction_budget_allocations: {
        Row: {
          allocated_amount: number
          budget_id: string
          created_at: string
          created_by: string
          id: string
          transaction_id: string
        }
        ComputedFields: never
        Insert: {
          allocated_amount: number
          budget_id: string
          created_at?: string
          created_by?: string
          id?: string
          transaction_id: string
        }
        Update: {
          allocated_amount?: number
          budget_id?: string
          created_at?: string
          created_by?: string
          id?: string
          transaction_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_transaction_budget_allocations_budget_id_fkey"
            columns: ["budget_id"]
            isOneToOne: false
            referencedRelation: "department_budgets"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transaction_budget_allocations_budget_id_fkey"
            columns: ["budget_id"]
            isOneToOne: false
            referencedRelation: "v_planning_budget_control"
            referencedColumns: ["budget_id"]
          },
          {
            foreignKeyName: "finance_transaction_budget_allocations_budget_id_fkey"
            columns: ["budget_id"]
            isOneToOne: false
            referencedRelation: "v_planning_budget_reconciliation"
            referencedColumns: ["budget_id"]
          },
          {
            foreignKeyName: "finance_transaction_budget_allocations_transaction_id_fkey"
            columns: ["transaction_id"]
            isOneToOne: false
            referencedRelation: "finance_transactions"
            referencedColumns: ["id"]
          },
        ]
      }
      finance_transactions: {
        Row: {
          amount: number
          category: string
          client_id: string | null
          contact_phone: string | null
          created_at: string
          created_by: string | null
          direction: string
          fee_amount: number
          fee_applied: boolean
          fee_rate: number
          gross_amount: number
          id: string
          label: string
          notes: string | null
          payment_method: string | null
          plantation_id: string | null
          profile_id: string | null
          proof_mime_type: string | null
          proof_name: string | null
          proof_path: string | null
          reference: string | null
          source_id: string | null
          source_type: string | null
          status: string
          transaction_date: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          category: string
          client_id?: string | null
          contact_phone?: string | null
          created_at?: string
          created_by?: string | null
          direction: string
          fee_amount?: number
          fee_applied?: boolean
          fee_rate?: number
          gross_amount?: number
          id?: string
          label: string
          notes?: string | null
          payment_method?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          proof_mime_type?: string | null
          proof_name?: string | null
          proof_path?: string | null
          reference?: string | null
          source_id?: string | null
          source_type?: string | null
          status?: string
          transaction_date?: string
          updated_at?: string
        }
        Update: {
          amount?: number
          category?: string
          client_id?: string | null
          contact_phone?: string | null
          created_at?: string
          created_by?: string | null
          direction?: string
          fee_amount?: number
          fee_applied?: boolean
          fee_rate?: number
          gross_amount?: number
          id?: string
          label?: string
          notes?: string | null
          payment_method?: string | null
          plantation_id?: string | null
          profile_id?: string | null
          proof_mime_type?: string | null
          proof_name?: string | null
          proof_path?: string | null
          reference?: string | null
          source_id?: string | null
          source_type?: string | null
          status?: string
          transaction_date?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_transactions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "finance_transactions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "finance_transactions_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "finance_transactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      foncier_mobilizer_referrals: {
        Row: {
          commentaire: string | null
          created_at: string
          email: string | null
          experience: string | null
          id: string
          localite: string | null
          nom_complet: string
          referred_by: string
          statut: string
          telephone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          commentaire?: string | null
          created_at?: string
          email?: string | null
          experience?: string | null
          id?: string
          localite?: string | null
          nom_complet: string
          referred_by: string
          statut?: string
          telephone: string
          updated_at?: string
        }
        Update: {
          commentaire?: string | null
          created_at?: string
          email?: string | null
          experience?: string | null
          id?: string
          localite?: string | null
          nom_complet?: string
          referred_by?: string
          statut?: string
          telephone?: string
          updated_at?: string
        }
        Relationships: []
      }
      foncier_parcelle_litiges: {
        Row: {
          convention_id: string | null
          created_at: string
          created_by: string
          description: string | null
          documents: NonNullable<Json>
          id: string
          motif: string
          parcelle_id: string
          resolved_at: string | null
          resolved_by: string | null
          statut: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          convention_id?: string | null
          created_at?: string
          created_by?: string
          description?: string | null
          documents?: NonNullable<Json>
          id?: string
          motif: string
          parcelle_id: string
          resolved_at?: string | null
          resolved_by?: string | null
          statut?: string
          updated_at?: string
        }
        Update: {
          convention_id?: string | null
          created_at?: string
          created_by?: string
          description?: string | null
          documents?: NonNullable<Json>
          id?: string
          motif?: string
          parcelle_id?: string
          resolved_at?: string | null
          resolved_by?: string | null
          statut?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "foncier_parcelle_litiges_convention_id_fkey"
            columns: ["convention_id"]
            isOneToOne: false
            referencedRelation: "conventions_foncieres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "foncier_parcelle_litiges_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      grille_remuneration: {
        Row: {
          actif: boolean | null
          annee_application: number | null
          code_regle: string | null
          created_at: string | null
          description: string | null
          id: string
          montant: number | null
          offre_code: string | null
          role_cible: string
          taux_pourcentage: number | null
          type_remuneration: string
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          annee_application?: number | null
          code_regle?: string | null
          created_at?: string | null
          description?: string | null
          id?: string
          montant?: number | null
          offre_code?: string | null
          role_cible: string
          taux_pourcentage?: number | null
          type_remuneration: string
          updated_at?: string | null
        }
        Update: {
          actif?: boolean | null
          annee_application?: number | null
          code_regle?: string | null
          created_at?: string | null
          description?: string | null
          id?: string
          montant?: number | null
          offre_code?: string | null
          role_cible?: string
          taux_pourcentage?: number | null
          type_remuneration?: string
          updated_at?: string | null
        }
        Relationships: []
      }
      historique_actions: {
        Row: {
          action: string
          client_id: string | null
          created_at: string
          details: Json | null
          entity_id: string | null
          entity_type: string | null
          id: string
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          client_id?: string | null
          created_at?: string
          details?: Json | null
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          action?: string
          client_id?: string | null
          created_at?: string
          details?: Json | null
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "historique_actions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "historique_actions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "historique_actions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "historique_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      historique_activites: {
        Row: {
          action: string
          ancien_valeurs: Json | null
          created_at: string | null
          details: string | null
          id: string
          ip_address: string | null
          nouvelles_valeurs: Json | null
          record_id: string | null
          table_name: string
          user_agent: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          ancien_valeurs?: Json | null
          created_at?: string | null
          details?: string | null
          id?: string
          ip_address?: string | null
          nouvelles_valeurs?: Json | null
          record_id?: string | null
          table_name: string
          user_agent?: string | null
          user_id?: string | null
        }
        Update: {
          action?: string
          ancien_valeurs?: Json | null
          created_at?: string | null
          details?: string | null
          id?: string
          ip_address?: string | null
          nouvelles_valeurs?: Json | null
          record_id?: string | null
          table_name?: string
          user_agent?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      imported_phone_contacts: {
        Row: {
          contact_key: string
          email: string | null
          id: string
          imported_at: string
          last_error: string | null
          lead_id: string | null
          nom: string | null
          phone: string | null
          prenoms: string | null
          secondary_phone: string | null
          selected: boolean
          source: string
          status: string
          updated_at: string
          user_id: string
          whatsapp_primary: boolean
          whatsapp_secondary: boolean
        }
        ComputedFields: never
        Insert: {
          contact_key: string
          email?: string | null
          id?: string
          imported_at?: string
          last_error?: string | null
          lead_id?: string | null
          nom?: string | null
          phone?: string | null
          prenoms?: string | null
          secondary_phone?: string | null
          selected?: boolean
          source?: string
          status?: string
          updated_at?: string
          user_id: string
          whatsapp_primary?: boolean
          whatsapp_secondary?: boolean
        }
        Update: {
          contact_key?: string
          email?: string | null
          id?: string
          imported_at?: string
          last_error?: string | null
          lead_id?: string | null
          nom?: string | null
          phone?: string | null
          prenoms?: string | null
          secondary_phone?: string | null
          selected?: boolean
          source?: string
          status?: string
          updated_at?: string
          user_id?: string
          whatsapp_primary?: boolean
          whatsapp_secondary?: boolean
        }
        Relationships: []
      }
      independent_service_catalog: {
        Row: {
          active: boolean
          code: string
          created_at: string
          default_unit: string
          description: string | null
          designation: string
          id: string
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          code: string
          created_at?: string
          default_unit?: string
          description?: string | null
          designation: string
          id?: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          active?: boolean
          code?: string
          created_at?: string
          default_unit?: string
          description?: string | null
          designation?: string
          id?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      independent_service_customers: {
        Row: {
          archived_at: string | null
          created_at: string
          created_by: string | null
          customer_type: string
          departement_id: string | null
          details: NonNullable<Json>
          display_name: string
          district_id: string | null
          domicile: string | null
          email: string | null
          id: string
          locality: string | null
          region_id: string | null
          sous_prefecture_id: string | null
          telephone: string
          updated_at: string
          updated_by: string | null
          village_id: string | null
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          created_at?: string
          created_by?: string | null
          customer_type: string
          departement_id?: string | null
          details?: NonNullable<Json>
          display_name: string
          district_id?: string | null
          domicile?: string | null
          email?: string | null
          id?: string
          locality?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          telephone: string
          updated_at?: string
          updated_by?: string | null
          village_id?: string | null
        }
        Update: {
          archived_at?: string | null
          created_at?: string
          created_by?: string | null
          customer_type?: string
          departement_id?: string | null
          details?: NonNullable<Json>
          display_name?: string
          district_id?: string | null
          domicile?: string | null
          email?: string | null
          id?: string
          locality?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          telephone?: string
          updated_at?: string
          updated_by?: string | null
          village_id?: string | null
        }
        Relationships: []
      }
      independent_service_events: {
        Row: {
          actor_id: string | null
          actor_type: string
          created_at: string
          details: NonNullable<Json>
          event_code: string
          id: string
          proforma_id: string
          reason: string | null
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          actor_type: string
          created_at?: string
          details?: NonNullable<Json>
          event_code: string
          id?: string
          proforma_id: string
          reason?: string | null
        }
        Update: {
          actor_id?: string | null
          actor_type?: string
          created_at?: string
          details?: NonNullable<Json>
          event_code?: string
          id?: string
          proforma_id?: string
          reason?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_events_proforma_id_fkey"
            columns: ["proforma_id"]
            isOneToOne: false
            referencedRelation: "independent_service_proformas"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_invoices: {
        Row: {
          amount_due: number
          amount_paid: number
          created_at: string
          created_by: string | null
          currency: string
          id: string
          invoice_number: string
          issued_at: string
          proforma_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount_due: number
          amount_paid?: number
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          invoice_number: string
          issued_at?: string
          proforma_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          amount_due?: number
          amount_paid?: number
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          invoice_number?: string
          issued_at?: string
          proforma_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_invoices_proforma_id_fkey"
            columns: ["proforma_id"]
            isOneToOne: false
            referencedRelation: "independent_service_proformas"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_items: {
        Row: {
          amount: number
          annexe_active: boolean
          annexe_prix: number
          annexe_qualite: string | null
          catalog_id: string | null
          created_at: string
          description: string | null
          designation: string
          hectares: number | null
          id: string
          proforma_id: string
          quantity: number
          sort_order: number
          unit: string
          unit_price: number
        }
        ComputedFields: never
        Insert: {
          amount: number
          annexe_active?: boolean
          annexe_prix?: number
          annexe_qualite?: string | null
          catalog_id?: string | null
          created_at?: string
          description?: string | null
          designation: string
          hectares?: number | null
          id?: string
          proforma_id: string
          quantity: number
          sort_order?: number
          unit: string
          unit_price: number
        }
        Update: {
          amount?: number
          annexe_active?: boolean
          annexe_prix?: number
          annexe_qualite?: string | null
          catalog_id?: string | null
          created_at?: string
          description?: string | null
          designation?: string
          hectares?: number | null
          id?: string
          proforma_id?: string
          quantity?: number
          sort_order?: number
          unit?: string
          unit_price?: number
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_items_catalog_id_fkey"
            columns: ["catalog_id"]
            isOneToOne: false
            referencedRelation: "independent_service_catalog"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "independent_service_items_proforma_id_fkey"
            columns: ["proforma_id"]
            isOneToOne: false
            referencedRelation: "independent_service_proformas"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_payments: {
        Row: {
          amount: number
          checkout_url: string | null
          created_at: string
          currency: string
          id: string
          idempotency_key: string
          invoice_id: string
          provider: string
          provider_payload: NonNullable<Json>
          provider_transaction_id: string | null
          status: string
          updated_at: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          checkout_url?: string | null
          created_at?: string
          currency?: string
          id?: string
          idempotency_key: string
          invoice_id: string
          provider?: string
          provider_payload?: NonNullable<Json>
          provider_transaction_id?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
        }
        Update: {
          amount?: number
          checkout_url?: string | null
          created_at?: string
          currency?: string
          id?: string
          idempotency_key?: string
          invoice_id?: string
          provider?: string
          provider_payload?: NonNullable<Json>
          provider_transaction_id?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_payments_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "independent_service_invoices"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_portal_otps: {
        Row: {
          attempts: number
          code_hash: string
          created_at: string
          customer_id: string
          expires_at: string
          id: string
          phone_e164: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          code_hash: string
          created_at?: string
          customer_id: string
          expires_at: string
          id?: string
          phone_e164: string
          verified_at?: string | null
        }
        Update: {
          attempts?: number
          code_hash?: string
          created_at?: string
          customer_id?: string
          expires_at?: string
          id?: string
          phone_e164?: string
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_portal_otps_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "independent_service_customers"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_portal_sessions: {
        Row: {
          created_at: string
          customer_id: string
          expires_at: string
          id: string
          last_seen_at: string | null
          revoked_at: string | null
          token_hash: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_id: string
          expires_at: string
          id?: string
          last_seen_at?: string | null
          revoked_at?: string | null
          token_hash: string
        }
        Update: {
          created_at?: string
          customer_id?: string
          expires_at?: string
          id?: string
          last_seen_at?: string | null
          revoked_at?: string | null
          token_hash?: string
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_portal_sessions_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "independent_service_customers"
            referencedColumns: ["id"]
          },
        ]
      }
      independent_service_proformas: {
        Row: {
          accepted_at: string | null
          archived_at: string | null
          assigned_commercial_id: string | null
          client_email: string | null
          client_id: string
          client_locality: string | null
          client_name: string
          client_phone: string
          client_type: string
          completed_at: string | null
          created_at: string
          created_by: string | null
          currency: string
          id: string
          issued_at: string | null
          observations: string | null
          pdf_path: string | null
          previous_version_id: string | null
          reference: string
          refused_at: string | null
          status: string
          subtotal: number
          tax_amount: number
          title: string | null
          total_amount: number
          updated_at: string
          updated_by: string | null
          valid_until: string | null
          version: number
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          archived_at?: string | null
          assigned_commercial_id?: string | null
          client_email?: string | null
          client_id: string
          client_locality?: string | null
          client_name: string
          client_phone: string
          client_type?: string
          completed_at?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          issued_at?: string | null
          observations?: string | null
          pdf_path?: string | null
          previous_version_id?: string | null
          reference: string
          refused_at?: string | null
          status?: string
          subtotal?: number
          tax_amount?: number
          title?: string | null
          total_amount?: number
          updated_at?: string
          updated_by?: string | null
          valid_until?: string | null
          version?: number
        }
        Update: {
          accepted_at?: string | null
          archived_at?: string | null
          assigned_commercial_id?: string | null
          client_email?: string | null
          client_id?: string
          client_locality?: string | null
          client_name?: string
          client_phone?: string
          client_type?: string
          completed_at?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          id?: string
          issued_at?: string | null
          observations?: string | null
          pdf_path?: string | null
          previous_version_id?: string | null
          reference?: string
          refused_at?: string | null
          status?: string
          subtotal?: number
          tax_amount?: number
          title?: string | null
          total_amount?: number
          updated_at?: string
          updated_by?: string | null
          valid_until?: string | null
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "independent_service_proformas_customer_fk"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "independent_service_customers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "independent_service_proformas_previous_version_id_fkey"
            columns: ["previous_version_id"]
            isOneToOne: false
            referencedRelation: "independent_service_proformas"
            referencedColumns: ["id"]
          },
        ]
      }
      inspiration_display_history: {
        Row: {
          displayed_at: string
          displayed_to: string | null
          id: number
          message_id: string
        }
        ComputedFields: never
        Insert: {
          displayed_at?: string
          displayed_to?: string | null
          id?: never
          message_id: string
        }
        Update: {
          displayed_at?: string
          displayed_to?: string | null
          id?: never
          message_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "inspiration_display_history_message_id_fkey"
            columns: ["message_id"]
            isOneToOne: false
            referencedRelation: "inspiration_messages"
            referencedColumns: ["id"]
          },
        ]
      }
      inspiration_messages: {
        Row: {
          attribution: string
          category: string
          content: string
          content_kind: string
          created_at: string
          ends_at: string | null
          id: string
          is_active: boolean
          is_verified: boolean
          pinned_until: string | null
          source_reference: string | null
          source_url: string | null
          starts_at: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          attribution?: string
          category: string
          content: string
          content_kind?: string
          created_at?: string
          ends_at?: string | null
          id?: string
          is_active?: boolean
          is_verified?: boolean
          pinned_until?: string | null
          source_reference?: string | null
          source_url?: string | null
          starts_at?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          attribution?: string
          category?: string
          content?: string
          content_kind?: string
          created_at?: string
          ends_at?: string | null
          id?: string
          is_active?: boolean
          is_verified?: boolean
          pinned_until?: string | null
          source_reference?: string | null
          source_url?: string | null
          starts_at?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      internal_conversation_members: {
        Row: {
          conversation_id: string
          id: string
          joined_at: string
          last_read_at: string | null
          member_role: string
          muted: boolean
          profile_id: string
        }
        ComputedFields: never
        Insert: {
          conversation_id: string
          id?: string
          joined_at?: string
          last_read_at?: string | null
          member_role?: string
          muted?: boolean
          profile_id: string
        }
        Update: {
          conversation_id?: string
          id?: string
          joined_at?: string
          last_read_at?: string | null
          member_role?: string
          muted?: boolean
          profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_conversation_members_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "internal_conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_conversation_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_conversations: {
        Row: {
          conversation_type: string
          created_at: string
          created_by_profile_id: string
          id: string
          last_message_at: string
          title: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          conversation_type?: string
          created_at?: string
          created_by_profile_id: string
          id?: string
          last_message_at?: string
          title?: string | null
          updated_at?: string
        }
        Update: {
          conversation_type?: string
          created_at?: string
          created_by_profile_id?: string
          id?: string
          last_message_at?: string
          title?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_conversations_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_external_meeting_invites: {
        Row: {
          created_at: string
          created_by_profile_id: string
          expires_at: string
          id: string
          invitee_email: string | null
          invitee_name: string | null
          max_uses: number
          meeting_id: string
          revoked_at: string | null
          token_hash: string
          use_count: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_profile_id: string
          expires_at: string
          id?: string
          invitee_email?: string | null
          invitee_name?: string | null
          max_uses?: number
          meeting_id: string
          revoked_at?: string | null
          token_hash: string
          use_count?: number
        }
        Update: {
          created_at?: string
          created_by_profile_id?: string
          expires_at?: string
          id?: string
          invitee_email?: string | null
          invitee_name?: string | null
          max_uses?: number
          meeting_id?: string
          revoked_at?: string | null
          token_hash?: string
          use_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_external_meeting_invites_meeting_id_fkey"
            columns: ["meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
        ]
      }
      internal_meeting_attachments: {
        Row: {
          created_at: string
          file_name: string
          file_size: number
          id: string
          meeting_id: string
          mime_type: string | null
          storage_path: string
          uploaded_by_profile_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          file_name: string
          file_size?: number
          id?: string
          meeting_id: string
          mime_type?: string | null
          storage_path: string
          uploaded_by_profile_id: string
        }
        Update: {
          created_at?: string
          file_name?: string
          file_size?: number
          id?: string
          meeting_id?: string
          mime_type?: string | null
          storage_path?: string
          uploaded_by_profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_meeting_attachments_meeting_id_fkey"
            columns: ["meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_meeting_files: {
        Row: {
          content_type: string | null
          created_at: string
          file_name: string
          file_size: number
          id: string
          meeting_id: string
          storage_path: string
          uploader_profile_id: string
        }
        ComputedFields: never
        Insert: {
          content_type?: string | null
          created_at?: string
          file_name: string
          file_size?: number
          id?: string
          meeting_id: string
          storage_path: string
          uploader_profile_id: string
        }
        Update: {
          content_type?: string | null
          created_at?: string
          file_name?: string
          file_size?: number
          id?: string
          meeting_id?: string
          storage_path?: string
          uploader_profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_meeting_files_meeting_id_fkey"
            columns: ["meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_files_uploader_profile_id_fkey"
            columns: ["uploader_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_meeting_participants: {
        Row: {
          invited_at: string
          joined_at: string | null
          left_at: string | null
          meeting_id: string
          participant_role: string
          profile_id: string
          response: string
        }
        ComputedFields: never
        Insert: {
          invited_at?: string
          joined_at?: string | null
          left_at?: string | null
          meeting_id: string
          participant_role?: string
          profile_id: string
          response?: string
        }
        Update: {
          invited_at?: string
          joined_at?: string | null
          left_at?: string | null
          meeting_id?: string
          participant_role?: string
          profile_id?: string
          response?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_meeting_participants_meeting_id_fkey"
            columns: ["meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_meeting_provider_config: {
        Row: {
          id: boolean
          provider: string
          public_server_url: string | null
          secret_configured: boolean
          updated_at: string
          updated_by_profile_id: string | null
        }
        ComputedFields: never
        Insert: {
          id?: boolean
          provider?: string
          public_server_url?: string | null
          secret_configured?: boolean
          updated_at?: string
          updated_by_profile_id?: string | null
        }
        Update: {
          id?: boolean
          provider?: string
          public_server_url?: string | null
          secret_configured?: boolean
          updated_at?: string
          updated_by_profile_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meeting_provider_config_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_meetings: {
        Row: {
          agenda: string | null
          created_at: string
          created_by_profile_id: string
          description: string | null
          ends_at: string
          id: string
          join_url: string | null
          provider: string
          provider_room_id: string | null
          starts_at: string
          status: string
          title: string
          updated_at: string
          visibility: string
        }
        ComputedFields: never
        Insert: {
          agenda?: string | null
          created_at?: string
          created_by_profile_id: string
          description?: string | null
          ends_at: string
          id?: string
          join_url?: string | null
          provider?: string
          provider_room_id?: string | null
          starts_at: string
          status?: string
          title: string
          updated_at?: string
          visibility?: string
        }
        Update: {
          agenda?: string | null
          created_at?: string
          created_by_profile_id?: string
          description?: string | null
          ends_at?: string
          id?: string
          join_url?: string | null
          provider?: string
          provider_room_id?: string | null
          starts_at?: string
          status?: string
          title?: string
          updated_at?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_meetings_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_message_attachments: {
        Row: {
          conversation_id: string
          created_at: string
          file_name: string
          file_size: number
          id: string
          message_id: string
          mime_type: string | null
          storage_path: string
          uploaded_by_profile_id: string
        }
        ComputedFields: never
        Insert: {
          conversation_id: string
          created_at?: string
          file_name: string
          file_size?: number
          id?: string
          message_id: string
          mime_type?: string | null
          storage_path: string
          uploaded_by_profile_id: string
        }
        Update: {
          conversation_id?: string
          created_at?: string
          file_name?: string
          file_size?: number
          id?: string
          message_id?: string
          mime_type?: string | null
          storage_path?: string
          uploaded_by_profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_message_attachments_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "internal_conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_message_id_fkey"
            columns: ["message_id"]
            isOneToOne: false
            referencedRelation: "internal_messages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_attachments_uploaded_by_profile_id_fkey"
            columns: ["uploaded_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_message_reactions: {
        Row: {
          created_at: string
          emoji: string
          message_id: string
          profile_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          emoji: string
          message_id: string
          profile_id: string
        }
        Update: {
          created_at?: string
          emoji?: string
          message_id?: string
          profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_message_reactions_message_id_fkey"
            columns: ["message_id"]
            isOneToOne: false
            referencedRelation: "internal_messages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_reactions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_message_receipts: {
        Row: {
          delivered_at: string | null
          message_id: string
          profile_id: string
          read_at: string | null
        }
        ComputedFields: never
        Insert: {
          delivered_at?: string | null
          message_id: string
          profile_id: string
          read_at?: string | null
        }
        Update: {
          delivered_at?: string | null
          message_id?: string
          profile_id?: string
          read_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "internal_message_receipts_message_id_fkey"
            columns: ["message_id"]
            isOneToOne: false
            referencedRelation: "internal_messages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_message_receipts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      internal_messages: {
        Row: {
          body: string
          conversation_id: string
          created_at: string
          deleted_at: string | null
          edited_at: string | null
          id: string
          message_type: string
          reply_to_id: string | null
          sender_profile_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          conversation_id: string
          created_at?: string
          deleted_at?: string | null
          edited_at?: string | null
          id?: string
          message_type?: string
          reply_to_id?: string | null
          sender_profile_id: string
        }
        Update: {
          body?: string
          conversation_id?: string
          created_at?: string
          deleted_at?: string | null
          edited_at?: string | null
          id?: string
          message_type?: string
          reply_to_id?: string | null
          sender_profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_messages_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "internal_conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_reply_to_id_fkey"
            columns: ["reply_to_id"]
            isOneToOne: false
            referencedRelation: "internal_messages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "internal_messages_sender_profile_id_fkey"
            columns: ["sender_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      interventions_techniques: {
        Row: {
          acquisition_id: string | null
          agent_technique_id: string | null
          client_id: string | null
          contenu_client: string | null
          convention_id: string | null
          cout: number | null
          created_at: string
          date_intervention: string
          densite_plants: number | null
          id: string
          lot_id: string | null
          nombre_plants_prevus: number | null
          nombre_plants_realises: number | null
          nombre_plants_remplaces: number | null
          observations: string | null
          parcelle_id: string | null
          plantation_id: string | null
          recommandations: string | null
          statut: string
          surface_reellement_plantee_ha: number | null
          ticket_id: string | null
          type_intervention: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          agent_technique_id?: string | null
          client_id?: string | null
          contenu_client?: string | null
          convention_id?: string | null
          cout?: number | null
          created_at?: string
          date_intervention?: string
          densite_plants?: number | null
          id?: string
          lot_id?: string | null
          nombre_plants_prevus?: number | null
          nombre_plants_realises?: number | null
          nombre_plants_remplaces?: number | null
          observations?: string | null
          parcelle_id?: string | null
          plantation_id?: string | null
          recommandations?: string | null
          statut?: string
          surface_reellement_plantee_ha?: number | null
          ticket_id?: string | null
          type_intervention?: string
          updated_at?: string
        }
        Update: {
          acquisition_id?: string | null
          agent_technique_id?: string | null
          client_id?: string | null
          contenu_client?: string | null
          convention_id?: string | null
          cout?: number | null
          created_at?: string
          date_intervention?: string
          densite_plants?: number | null
          id?: string
          lot_id?: string | null
          nombre_plants_prevus?: number | null
          nombre_plants_realises?: number | null
          nombre_plants_remplaces?: number | null
          observations?: string | null
          parcelle_id?: string | null
          plantation_id?: string | null
          recommandations?: string | null
          statut?: string
          surface_reellement_plantee_ha?: number | null
          ticket_id?: string | null
          type_intervention?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "interventions_techniques_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "interventions_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "interventions_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "interventions_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "interventions_techniques_convention_id_fkey"
            columns: ["convention_id"]
            isOneToOne: false
            referencedRelation: "conventions_foncieres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: false
            referencedRelation: "lots_hectares"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "interventions_techniques_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "tickets_techniques"
            referencedColumns: ["id"]
          },
        ]
      }
      kkiapay_events: {
        Row: {
          amount: number | null
          created_at: string | null
          fees: number | null
          id: string
          paiement_id: string | null
          processed: boolean | null
          processed_at: string | null
          raw_payload: Json | null
          reference: string | null
          signature_valid: boolean | null
          source: string | null
          status: string
          transaction_id: string
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          created_at?: string | null
          fees?: number | null
          id?: string
          paiement_id?: string | null
          processed?: boolean | null
          processed_at?: string | null
          raw_payload?: Json | null
          reference?: string | null
          signature_valid?: boolean | null
          source?: string | null
          status: string
          transaction_id: string
        }
        Update: {
          amount?: number | null
          created_at?: string | null
          fees?: number | null
          id?: string
          paiement_id?: string | null
          processed?: boolean | null
          processed_at?: string | null
          raw_payload?: Json | null
          reference?: string | null
          signature_valid?: boolean | null
          source?: string | null
          status?: string
          transaction_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "kkiapay_events_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
        ]
      }
      lead_historique: {
        Row: {
          acteur_id: string | null
          action: string
          ancienne_valeur: string | null
          champ: string | null
          commentaire: string | null
          created_at: string
          id: string
          lead_id: string
          nouvelle_valeur: string | null
        }
        ComputedFields: never
        Insert: {
          acteur_id?: string | null
          action: string
          ancienne_valeur?: string | null
          champ?: string | null
          commentaire?: string | null
          created_at?: string
          id?: string
          lead_id: string
          nouvelle_valeur?: string | null
        }
        Update: {
          acteur_id?: string | null
          action?: string
          ancienne_valeur?: string | null
          champ?: string | null
          commentaire?: string | null
          created_at?: string
          id?: string
          lead_id?: string
          nouvelle_valeur?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "lead_historique_lead_id_fkey"
            columns: ["lead_id"]
            isOneToOne: false
            referencedRelation: "leads"
            referencedColumns: ["id"]
          },
        ]
      }
      lead_relances: {
        Row: {
          canal: string
          commentaire: string | null
          commercial_id: string | null
          created_at: string
          date_relance: string
          id: string
          lead_id: string
          prochaine_relance: string | null
          resultat: string
        }
        ComputedFields: never
        Insert: {
          canal: string
          commentaire?: string | null
          commercial_id?: string | null
          created_at?: string
          date_relance?: string
          id?: string
          lead_id: string
          prochaine_relance?: string | null
          resultat: string
        }
        Update: {
          canal?: string
          commentaire?: string | null
          commercial_id?: string | null
          created_at?: string
          date_relance?: string
          id?: string
          lead_id?: string
          prochaine_relance?: string | null
          resultat?: string
        }
        Relationships: [
          {
            foreignKeyName: "lead_relances_lead_id_fkey"
            columns: ["lead_id"]
            isOneToOne: false
            referencedRelation: "leads"
            referencedColumns: ["id"]
          },
        ]
      }
      leads: {
        Row: {
          assigned_to: string | null
          campement_id: string | null
          campement_quartier: string | null
          civilite: string | null
          client_id: string | null
          commentaire: string | null
          converti_at: string | null
          created_at: string
          created_by: string | null
          creneau_prefere: string | null
          date_contact_souhaitee: string | null
          delai_demarrage: string | null
          denomination_sociale: string | null
          departement_id: string | null
          dispose_terrain: boolean
          district_id: string | null
          email: string | null
          est_diaspora: boolean
          etape_conversion: string | null
          etape_pipeline: string
          forme_juridique_code: string | null
          formule_code: string | null
          id: string
          id_unique: string | null
          lieu_residence: string | null
          localite: string | null
          metadata: NonNullable<Json>
          mode_contact_prefere: string | null
          nature_organisation_code: string | null
          nom: string
          nom_complet: string | null
          nombre_membres: number | null
          numero_enregistrement: string | null
          offre_code: string | null
          pays_diaspora: string | null
          prenoms: string
          prochaine_relance_at: string | null
          proprietaire_id: string | null
          prospect_id: string | null
          region_id: string | null
          region_residence: string | null
          responsable_legal_nom: string | null
          responsable_legal_prenoms: string | null
          responsable_legal_telephone: string | null
          source: string
          sous_prefecture_id: string | null
          statut: string
          superficie_a_valoriser_ha: number | null
          superficie_disponible_ha: number | null
          superficie_souhaitee_ha: number | null
          telephone: string
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          type_lead: string
          type_personne: string
          updated_at: string
          village_id: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          campement_id?: string | null
          campement_quartier?: string | null
          civilite?: string | null
          client_id?: string | null
          commentaire?: string | null
          converti_at?: string | null
          created_at?: string
          created_by?: string | null
          creneau_prefere?: string | null
          date_contact_souhaitee?: string | null
          delai_demarrage?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          dispose_terrain?: boolean
          district_id?: string | null
          email?: string | null
          est_diaspora?: boolean
          etape_conversion?: string | null
          etape_pipeline?: string
          forme_juridique_code?: string | null
          formule_code?: string | null
          id?: string
          id_unique?: string | null
          lieu_residence?: string | null
          localite?: string | null
          metadata?: NonNullable<Json>
          mode_contact_prefere?: string | null
          nature_organisation_code?: string | null
          nom: string
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          offre_code?: string | null
          pays_diaspora?: string | null
          prenoms: string
          prochaine_relance_at?: string | null
          proprietaire_id?: string | null
          prospect_id?: string | null
          region_id?: string | null
          region_residence?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          source?: string
          sous_prefecture_id?: string | null
          statut?: string
          superficie_a_valoriser_ha?: number | null
          superficie_disponible_ha?: number | null
          superficie_souhaitee_ha?: number | null
          telephone: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          type_lead?: string
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          assigned_to?: string | null
          campement_id?: string | null
          campement_quartier?: string | null
          civilite?: string | null
          client_id?: string | null
          commentaire?: string | null
          converti_at?: string | null
          created_at?: string
          created_by?: string | null
          creneau_prefere?: string | null
          date_contact_souhaitee?: string | null
          delai_demarrage?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          dispose_terrain?: boolean
          district_id?: string | null
          email?: string | null
          est_diaspora?: boolean
          etape_conversion?: string | null
          etape_pipeline?: string
          forme_juridique_code?: string | null
          formule_code?: string | null
          id?: string
          id_unique?: string | null
          lieu_residence?: string | null
          localite?: string | null
          metadata?: NonNullable<Json>
          mode_contact_prefere?: string | null
          nature_organisation_code?: string | null
          nom?: string
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          offre_code?: string | null
          pays_diaspora?: string | null
          prenoms?: string
          prochaine_relance_at?: string | null
          proprietaire_id?: string | null
          prospect_id?: string | null
          region_id?: string | null
          region_residence?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          source?: string
          sous_prefecture_id?: string | null
          statut?: string
          superficie_a_valoriser_ha?: number | null
          superficie_disponible_ha?: number | null
          superficie_souhaitee_ha?: number | null
          telephone?: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          type_lead?: string
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "leads_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "leads_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "leads_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_prospect_id_fkey"
            columns: ["prospect_id"]
            isOneToOne: false
            referencedRelation: "prospects"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      lots_hectares: {
        Row: {
          acquisition_id: string | null
          acremap_measurement_id: string | null
          acremap_plan_id: string | null
          assignee_account: string | null
          assignee_contact: string | null
          assignee_name: string | null
          assignee_owner_id: string | null
          bornes_gps: NonNullable<Json>
          centroid_lat: number | null
          centroid_lng: number | null
          certifie_geometre: boolean | null
          client_id: string | null
          code_lot: string | null
          convention_id: string | null
          created_at: string | null
          created_by: string | null
          date_attribution: string | null
          date_certification: string | null
          fichier_plan_url: string | null
          geometre_nom: string | null
          id: string
          notes: string | null
          numero_h: number
          parcelle_id: string | null
          part_morcellement: string | null
          part_type: string
          polygone_gps: Json | null
          reference: string | null
          statut: string | null
          surface_attribuee_ha: number
          surface_cible_m2: number | null
          surface_disponible_ha: number | null
          surface_ha: number | null
          surface_reelle_m2: number | null
          type_morcellement: string | null
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          acremap_measurement_id?: string | null
          acremap_plan_id?: string | null
          assignee_account?: string | null
          assignee_contact?: string | null
          assignee_name?: string | null
          assignee_owner_id?: string | null
          bornes_gps?: NonNullable<Json>
          centroid_lat?: number | null
          centroid_lng?: number | null
          certifie_geometre?: boolean | null
          client_id?: string | null
          code_lot?: string | null
          convention_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_attribution?: string | null
          date_certification?: string | null
          fichier_plan_url?: string | null
          geometre_nom?: string | null
          id?: string
          notes?: string | null
          numero_h: number
          parcelle_id?: string | null
          part_morcellement?: string | null
          part_type?: string
          polygone_gps?: Json | null
          reference?: string | null
          statut?: string | null
          surface_attribuee_ha?: number
          surface_cible_m2?: number | null
          surface_disponible_ha?: never
          surface_ha?: number | null
          surface_reelle_m2?: number | null
          type_morcellement?: string | null
          updated_at?: string | null
        }
        Update: {
          acquisition_id?: string | null
          acremap_measurement_id?: string | null
          acremap_plan_id?: string | null
          assignee_account?: string | null
          assignee_contact?: string | null
          assignee_name?: string | null
          assignee_owner_id?: string | null
          bornes_gps?: NonNullable<Json>
          centroid_lat?: number | null
          centroid_lng?: number | null
          certifie_geometre?: boolean | null
          client_id?: string | null
          code_lot?: string | null
          convention_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_attribution?: string | null
          date_certification?: string | null
          fichier_plan_url?: string | null
          geometre_nom?: string | null
          id?: string
          notes?: string | null
          numero_h?: number
          parcelle_id?: string | null
          part_morcellement?: string | null
          part_type?: string
          polygone_gps?: Json | null
          reference?: string | null
          statut?: string | null
          surface_attribuee_ha?: number
          surface_cible_m2?: number | null
          surface_disponible_ha?: never
          surface_ha?: number | null
          surface_reelle_m2?: number | null
          type_morcellement?: string | null
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "lots_hectares_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_acremap_measurement_id_fkey"
            columns: ["acremap_measurement_id"]
            isOneToOne: false
            referencedRelation: "acremap_measurements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_acremap_plan_id_fkey"
            columns: ["acremap_plan_id"]
            isOneToOne: false
            referencedRelation: "acremap_morcellement_plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_assignee_owner_id_fkey"
            columns: ["assignee_owner_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "lots_hectares_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "lots_hectares_convention_id_fkey"
            columns: ["convention_id"]
            isOneToOne: false
            referencedRelation: "conventions_foncieres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lots_hectares_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_attachment_shares: {
        Row: {
          content_type: string
          created_at: string
          file_size: number
          filename: string
          id: string
          mailbox_id: string
          owner_user_id: string
          revoked_at: string | null
          storage_path: string
          token_hash: string
        }
        ComputedFields: never
        Insert: {
          content_type?: string
          created_at?: string
          file_size: number
          filename: string
          id?: string
          mailbox_id: string
          owner_user_id: string
          revoked_at?: string | null
          storage_path: string
          token_hash: string
        }
        Update: {
          content_type?: string
          created_at?: string
          file_size?: number
          filename?: string
          id?: string
          mailbox_id?: string
          owner_user_id?: string
          revoked_at?: string | null
          storage_path?: string
          token_hash?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_attachment_shares_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_auto_reply_log: {
        Row: {
          created_at: string
          error_message: string | null
          id: string
          mailbox_id: string
          owner_user_id: string
          processed_at: string | null
          sender_email: string
          sender_key: string
          status: string
          subject: string
          subject_key: string
          uid: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          error_message?: string | null
          id?: string
          mailbox_id: string
          owner_user_id: string
          processed_at?: string | null
          sender_email?: string
          sender_key: string
          status: string
          subject?: string
          subject_key: string
          uid: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          error_message?: string | null
          id?: string
          mailbox_id?: string
          owner_user_id?: string
          processed_at?: string | null
          sender_email?: string
          sender_key?: string
          status?: string
          subject?: string
          subject_key?: string
          uid?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_auto_reply_log_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_auto_reply_state: {
        Row: {
          locked_until: string | null
          singleton: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          locked_until?: string | null
          singleton?: boolean
          updated_at?: string
        }
        Update: {
          locked_until?: string | null
          singleton?: boolean
          updated_at?: string
        }
        Relationships: []
      }
      mail_direction_forward_log: {
        Row: {
          error_message: string | null
          forwarded_at: string | null
          mailbox_id: string
          sender: string
          status: string
          subject: string
          uid: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          error_message?: string | null
          forwarded_at?: string | null
          mailbox_id: string
          sender?: string
          status: string
          subject?: string
          uid: number
          updated_at?: string
        }
        Update: {
          error_message?: string | null
          forwarded_at?: string | null
          mailbox_id?: string
          sender?: string
          status?: string
          subject?: string
          uid?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_direction_forward_log_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_direction_forward_state: {
        Row: {
          enabled_at: string
          last_uid: number
          locked_until: string | null
          mailbox_id: string
          singleton: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          enabled_at?: string
          last_uid?: number
          locked_until?: string | null
          mailbox_id: string
          singleton?: boolean
          updated_at?: string
        }
        Update: {
          enabled_at?: string
          last_uid?: number
          locked_until?: string | null
          mailbox_id?: string
          singleton?: boolean
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_direction_forward_state_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_distribution_lists: {
        Row: {
          alias_email: string
          created_at: string
          display_name: string
          enabled: boolean
          member_emails: string[]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          alias_email: string
          created_at?: string
          display_name: string
          enabled?: boolean
          member_emails?: string[]
          updated_at?: string
        }
        Update: {
          alias_email?: string
          created_at?: string
          display_name?: string
          enabled?: boolean
          member_emails?: string[]
          updated_at?: string
        }
        Relationships: []
      }
      mail_drafts: {
        Row: {
          attachments: NonNullable<Json>
          bcc_addresses: NonNullable<Json>
          cc_addresses: NonNullable<Json>
          created_at: string
          html_body: string
          id: string
          mailbox_id: string | null
          owner_user_id: string
          subject: string
          text_body: string
          to_addresses: NonNullable<Json>
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          attachments?: NonNullable<Json>
          bcc_addresses?: NonNullable<Json>
          cc_addresses?: NonNullable<Json>
          created_at?: string
          html_body?: string
          id?: string
          mailbox_id?: string | null
          owner_user_id: string
          subject?: string
          text_body?: string
          to_addresses?: NonNullable<Json>
          updated_at?: string
        }
        Update: {
          attachments?: NonNullable<Json>
          bcc_addresses?: NonNullable<Json>
          cc_addresses?: NonNullable<Json>
          created_at?: string
          html_body?: string
          id?: string
          mailbox_id?: string | null
          owner_user_id?: string
          subject?: string
          text_body?: string
          to_addresses?: NonNullable<Json>
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_drafts_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      mail_scheduled_messages: {
        Row: {
          attachments: NonNullable<Json>
          bcc_addresses: NonNullable<Json>
          bounce_reason: string | null
          bounced_at: string | null
          cc_addresses: NonNullable<Json>
          created_at: string
          delivery_status: string
          envelope_to_addresses: string[] | null
          error_message: string | null
          html_body: string
          id: string
          last_delivery_check_at: string | null
          mailbox_id: string
          owner_user_id: string
          processing_at: string | null
          provider_message_id: string | null
          retry_of: string | null
          send_at: string
          sent_at: string | null
          smtp_response: string | null
          status: string
          subject: string
          text_body: string
          to_addresses: NonNullable<Json>
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          attachments?: NonNullable<Json>
          bcc_addresses?: NonNullable<Json>
          bounce_reason?: string | null
          bounced_at?: string | null
          cc_addresses?: NonNullable<Json>
          created_at?: string
          delivery_status?: string
          envelope_to_addresses?: string[] | null
          error_message?: string | null
          html_body?: string
          id?: string
          last_delivery_check_at?: string | null
          mailbox_id: string
          owner_user_id: string
          processing_at?: string | null
          provider_message_id?: string | null
          retry_of?: string | null
          send_at: string
          sent_at?: string | null
          smtp_response?: string | null
          status?: string
          subject: string
          text_body?: string
          to_addresses?: NonNullable<Json>
          updated_at?: string
        }
        Update: {
          attachments?: NonNullable<Json>
          bcc_addresses?: NonNullable<Json>
          bounce_reason?: string | null
          bounced_at?: string | null
          cc_addresses?: NonNullable<Json>
          created_at?: string
          delivery_status?: string
          envelope_to_addresses?: string[] | null
          error_message?: string | null
          html_body?: string
          id?: string
          last_delivery_check_at?: string | null
          mailbox_id?: string
          owner_user_id?: string
          processing_at?: string | null
          provider_message_id?: string | null
          retry_of?: string | null
          send_at?: string
          sent_at?: string | null
          smtp_response?: string | null
          status?: string
          subject?: string
          text_body?: string
          to_addresses?: NonNullable<Json>
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mail_scheduled_messages_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mail_scheduled_messages_retry_of_fkey"
            columns: ["retry_of"]
            isOneToOne: false
            referencedRelation: "mail_scheduled_messages"
            referencedColumns: ["id"]
          },
        ]
      }
      mailbox_connections: {
        Row: {
          auto_reply_body: string
          auto_reply_enabled: boolean
          auto_reply_enabled_at: string | null
          auto_reply_last_uid: number
          auto_reply_subject: string
          created_at: string
          credential_key_version: number
          display_name: string
          email_address: string
          id: string
          imap_host: string
          imap_port: number
          is_default: boolean
          last_error: string | null
          last_sync_at: string | null
          mailbox_photo_path: string | null
          owner_profile_id: string | null
          owner_user_id: string
          password_ciphertext: string
          password_iv: string
          password_tag: string
          signature_email: string | null
          signature_html: string
          signature_name: string | null
          signature_phone: string | null
          signature_position: string | null
          smtp_host: string
          smtp_port: number
          smtp_secure: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          auto_reply_body?: string
          auto_reply_enabled?: boolean
          auto_reply_enabled_at?: string | null
          auto_reply_last_uid?: number
          auto_reply_subject?: string
          created_at?: string
          credential_key_version?: number
          display_name?: string
          email_address: string
          id?: string
          imap_host?: string
          imap_port?: number
          is_default?: boolean
          last_error?: string | null
          last_sync_at?: string | null
          mailbox_photo_path?: string | null
          owner_profile_id?: string | null
          owner_user_id: string
          password_ciphertext: string
          password_iv: string
          password_tag: string
          signature_email?: string | null
          signature_html?: string
          signature_name?: string | null
          signature_phone?: string | null
          signature_position?: string | null
          smtp_host?: string
          smtp_port?: number
          smtp_secure?: boolean
          updated_at?: string
        }
        Update: {
          auto_reply_body?: string
          auto_reply_enabled?: boolean
          auto_reply_enabled_at?: string | null
          auto_reply_last_uid?: number
          auto_reply_subject?: string
          created_at?: string
          credential_key_version?: number
          display_name?: string
          email_address?: string
          id?: string
          imap_host?: string
          imap_port?: number
          is_default?: boolean
          last_error?: string | null
          last_sync_at?: string | null
          mailbox_photo_path?: string | null
          owner_profile_id?: string | null
          owner_user_id?: string
          password_ciphertext?: string
          password_iv?: string
          password_tag?: string
          signature_email?: string | null
          signature_html?: string
          signature_name?: string | null
          signature_phone?: string | null
          signature_position?: string | null
          smtp_host?: string
          smtp_port?: number
          smtp_secure?: boolean
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "mailbox_connections_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      mailbox_sync_cursors: {
        Row: {
          folder: string
          last_uid: number
          mailbox_id: string
          owner_user_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          folder: string
          last_uid?: number
          mailbox_id: string
          owner_user_id: string
          updated_at?: string
        }
        Update: {
          folder?: string
          last_uid?: number
          mailbox_id?: string
          owner_user_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "mailbox_sync_cursors_mailbox_id_fkey"
            columns: ["mailbox_id"]
            isOneToOne: false
            referencedRelation: "mailbox_connections"
            referencedColumns: ["id"]
          },
        ]
      }
      notification_automations: {
        Row: {
          actif: boolean
          canal: string
          code: string
          conditions: NonNullable<Json>
          contenu: string
          cooldown_minutes: number
          created_at: string
          created_by: string | null
          criteres: NonNullable<Json>
          derniere_execution_at: string | null
          description: string | null
          evenement: string
          id: string
          media_attachments: NonNullable<Json>
          nom: string
          sujet: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          canal?: string
          code: string
          conditions?: NonNullable<Json>
          contenu: string
          cooldown_minutes?: number
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          derniere_execution_at?: string | null
          description?: string | null
          evenement: string
          id?: string
          media_attachments?: NonNullable<Json>
          nom: string
          sujet?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          actif?: boolean
          canal?: string
          code?: string
          conditions?: NonNullable<Json>
          contenu?: string
          cooldown_minutes?: number
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          derniere_execution_at?: string | null
          description?: string | null
          evenement?: string
          id?: string
          media_attachments?: NonNullable<Json>
          nom?: string
          sujet?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_automations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_automations_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      notification_campaigns: {
        Row: {
          canal: string
          contenu: string
          created_at: string
          created_by: string | null
          criteres: NonNullable<Json>
          demarre_le: string | null
          description: string | null
          id: string
          media_attachments: NonNullable<Json>
          nom: string
          programme_le: string | null
          segment_id: string | null
          statut: string
          sujet: string | null
          termine_le: string | null
          total_destinataires: number
          total_echecs: number
          total_envoyes: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          canal?: string
          contenu: string
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          demarre_le?: string | null
          description?: string | null
          id?: string
          media_attachments?: NonNullable<Json>
          nom: string
          programme_le?: string | null
          segment_id?: string | null
          statut?: string
          sujet?: string | null
          termine_le?: string | null
          total_destinataires?: number
          total_echecs?: number
          total_envoyes?: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          canal?: string
          contenu?: string
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          demarre_le?: string | null
          description?: string | null
          id?: string
          media_attachments?: NonNullable<Json>
          nom?: string
          programme_le?: string | null
          segment_id?: string | null
          statut?: string
          sujet?: string | null
          termine_le?: string | null
          total_destinataires?: number
          total_echecs?: number
          total_envoyes?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_segment_id_fkey"
            columns: ["segment_id"]
            isOneToOne: false
            referencedRelation: "notification_segments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_campaigns_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      notification_channel_policy: {
        Row: {
          domestic_channel: string
          domestic_country_calling_code: string
          id: boolean
          international_channel: string
          sms_content_max_characters: number
          sms_max_characters: number
          sms_sender_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          domestic_channel?: string
          domestic_country_calling_code?: string
          id?: boolean
          international_channel?: string
          sms_content_max_characters?: number
          sms_max_characters?: number
          sms_sender_id?: string
          updated_at?: string
        }
        Update: {
          domestic_channel?: string
          domestic_country_calling_code?: string
          id?: boolean
          international_channel?: string
          sms_content_max_characters?: number
          sms_max_characters?: number
          sms_sender_id?: string
          updated_at?: string
        }
        Relationships: []
      }
      notification_client_preferences: {
        Row: {
          canal_finalisation: string
          canal_rappel: string
          client_id: string
          email_consent_at: string | null
          email_consent_source: string | null
          email_notifications_enabled: boolean
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          canal_finalisation?: string
          canal_rappel?: string
          client_id: string
          email_consent_at?: string | null
          email_consent_source?: string | null
          email_notifications_enabled?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          canal_finalisation?: string
          canal_rappel?: string
          client_id?: string
          email_consent_at?: string | null
          email_consent_source?: string | null
          email_notifications_enabled?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_client_preferences_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_client_preferences_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "notification_client_preferences_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: true
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      notification_cron_state: {
        Row: {
          id: boolean
          last_run_at: string | null
        }
        ComputedFields: never
        Insert: {
          id?: boolean
          last_run_at?: string | null
        }
        Update: {
          id?: boolean
          last_run_at?: string | null
        }
        Relationships: []
      }
      notification_deliveries: {
        Row: {
          automation_id: string | null
          campaign_id: string | null
          canal: string
          contenu: string | null
          created_at: string
          dedupe_key: string
          delivered_at: string | null
          erreur: string | null
          fournisseur: string | null
          id: string
          media_attachments: NonNullable<Json>
          metadata: NonNullable<Json>
          provider_message_id: string | null
          provider_status: string | null
          read_at: string | null
          recipient_email: string | null
          recipient_name: string | null
          recipient_phone: string | null
          sent_at: string | null
          source_id: string | null
          source_type: string | null
          statut: string
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          automation_id?: string | null
          campaign_id?: string | null
          canal: string
          contenu?: string | null
          created_at?: string
          dedupe_key: string
          delivered_at?: string | null
          erreur?: string | null
          fournisseur?: string | null
          id?: string
          media_attachments?: NonNullable<Json>
          metadata?: NonNullable<Json>
          provider_message_id?: string | null
          provider_status?: string | null
          read_at?: string | null
          recipient_email?: string | null
          recipient_name?: string | null
          recipient_phone?: string | null
          sent_at?: string | null
          source_id?: string | null
          source_type?: string | null
          statut?: string
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          automation_id?: string | null
          campaign_id?: string | null
          canal?: string
          contenu?: string | null
          created_at?: string
          dedupe_key?: string
          delivered_at?: string | null
          erreur?: string | null
          fournisseur?: string | null
          id?: string
          media_attachments?: NonNullable<Json>
          metadata?: NonNullable<Json>
          provider_message_id?: string | null
          provider_status?: string | null
          read_at?: string | null
          recipient_email?: string | null
          recipient_name?: string | null
          recipient_phone?: string | null
          sent_at?: string | null
          source_id?: string | null
          source_type?: string | null
          statut?: string
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_deliveries_automation_id_fkey"
            columns: ["automation_id"]
            isOneToOne: false
            referencedRelation: "notification_automations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_deliveries_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "notification_campaigns"
            referencedColumns: ["id"]
          },
        ]
      }
      notification_delivery_attempts: {
        Row: {
          attempt_number: number
          created_at: string
          delivery_id: string
          finished_at: string | null
          id: string
          provider_error: string | null
          provider_message_id: string | null
          provider_status: string | null
          started_at: string
          statut: string
        }
        ComputedFields: never
        Insert: {
          attempt_number: number
          created_at?: string
          delivery_id: string
          finished_at?: string | null
          id?: string
          provider_error?: string | null
          provider_message_id?: string | null
          provider_status?: string | null
          started_at?: string
          statut?: string
        }
        Update: {
          attempt_number?: number
          created_at?: string
          delivery_id?: string
          finished_at?: string | null
          id?: string
          provider_error?: string | null
          provider_message_id?: string | null
          provider_status?: string | null
          started_at?: string
          statut?: string
        }
        Relationships: [
          {
            foreignKeyName: "notification_delivery_attempts_delivery_id_fkey"
            columns: ["delivery_id"]
            isOneToOne: false
            referencedRelation: "notification_deliveries"
            referencedColumns: ["id"]
          },
        ]
      }
      notification_event_outbox: {
        Row: {
          claimed_at: string | null
          context: NonNullable<Json>
          created_at: string
          derniere_erreur: string | null
          event_code: string
          id: string
          processed_at: string | null
          statut: string
          tentatives: number
        }
        ComputedFields: never
        Insert: {
          claimed_at?: string | null
          context?: NonNullable<Json>
          created_at?: string
          derniere_erreur?: string | null
          event_code: string
          id?: string
          processed_at?: string | null
          statut?: string
          tentatives?: number
        }
        Update: {
          claimed_at?: string | null
          context?: NonNullable<Json>
          created_at?: string
          derniere_erreur?: string | null
          event_code?: string
          id?: string
          processed_at?: string | null
          statut?: string
          tentatives?: number
        }
        Relationships: []
      }
      notification_provider_events: {
        Row: {
          canal: string | null
          created_at: string
          event_type: string
          fournisseur: string
          id: string
          payload: NonNullable<Json>
          processed: boolean
          provider_message_id: string | null
        }
        ComputedFields: never
        Insert: {
          canal?: string | null
          created_at?: string
          event_type: string
          fournisseur: string
          id?: string
          payload?: NonNullable<Json>
          processed?: boolean
          provider_message_id?: string | null
        }
        Update: {
          canal?: string | null
          created_at?: string
          event_type?: string
          fournisseur?: string
          id?: string
          payload?: NonNullable<Json>
          processed?: boolean
          provider_message_id?: string | null
        }
        Relationships: []
      }
      notification_provider_webhook_receipts: {
        Row: {
          event_id: string
          event_type: string
          fournisseur: string
          id: string
          payload: NonNullable<Json>
          processed_at: string | null
          processing_error: string | null
          provider_message_id: string | null
          received_at: string
        }
        ComputedFields: never
        Insert: {
          event_id: string
          event_type: string
          fournisseur: string
          id?: string
          payload?: NonNullable<Json>
          processed_at?: string | null
          processing_error?: string | null
          provider_message_id?: string | null
          received_at?: string
        }
        Update: {
          event_id?: string
          event_type?: string
          fournisseur?: string
          id?: string
          payload?: NonNullable<Json>
          processed_at?: string | null
          processing_error?: string | null
          provider_message_id?: string | null
          received_at?: string
        }
        Relationships: []
      }
      notification_segments: {
        Row: {
          actif: boolean
          code: string
          created_at: string
          created_by: string | null
          criteres: NonNullable<Json>
          description: string | null
          id: string
          nom: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          code: string
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          description?: string | null
          id?: string
          nom: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          actif?: boolean
          code?: string
          created_at?: string
          created_by?: string | null
          criteres?: NonNullable<Json>
          description?: string | null
          id?: string
          nom?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_segments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "notification_segments_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      notification_send_guard: {
        Row: {
          channel: string
          content_hash: string
          created_at: string
          expires_at: string
          fingerprint: string
          id: string
          provider_message_id: string | null
          recipient_key: string
          status: string
        }
        ComputedFields: never
        Insert: {
          channel: string
          content_hash: string
          created_at?: string
          expires_at?: string
          fingerprint: string
          id?: string
          provider_message_id?: string | null
          recipient_key: string
          status?: string
        }
        Update: {
          channel?: string
          content_hash?: string
          created_at?: string
          expires_at?: string
          fingerprint?: string
          id?: string
          provider_message_id?: string | null
          recipient_key?: string
          status?: string
        }
        Relationships: []
      }
      notification_templates: {
        Row: {
          actif: boolean
          canal: string
          code: string
          contenu: string
          created_at: string
          created_by: string | null
          evenement: string
          id: string
          media_attachments: NonNullable<Json>
          nom: string
          parcours: string
          sujet: string | null
          updated_at: string
          updated_by: string | null
          variables: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          canal?: string
          code: string
          contenu: string
          created_at?: string
          created_by?: string | null
          evenement: string
          id?: string
          media_attachments?: NonNullable<Json>
          nom: string
          parcours?: string
          sujet?: string | null
          updated_at?: string
          updated_by?: string | null
          variables?: NonNullable<Json>
        }
        Update: {
          actif?: boolean
          canal?: string
          code?: string
          contenu?: string
          created_at?: string
          created_by?: string | null
          evenement?: string
          id?: string
          media_attachments?: NonNullable<Json>
          nom?: string
          parcours?: string
          sujet?: string | null
          updated_at?: string
          updated_by?: string | null
          variables?: NonNullable<Json>
        }
        Relationships: []
      }
      notifications: {
        Row: {
          created_at: string | null
          data: Json | null
          dedupe_key: string | null
          id: string
          message: string
          read: boolean | null
          read_at: string | null
          title: string
          type: string
          updated_at: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          data?: Json | null
          dedupe_key?: string | null
          id?: string
          message: string
          read?: boolean | null
          read_at?: string | null
          title: string
          type: string
          updated_at?: string | null
          user_id: string
        }
        Update: {
          created_at?: string | null
          data?: Json | null
          dedupe_key?: string | null
          id?: string
          message?: string
          read?: boolean | null
          read_at?: string | null
          title?: string
          type?: string
          updated_at?: string | null
          user_id?: string
        }
        Relationships: []
      }
      offre_formulaire_contrats: {
        Row: {
          actif: boolean
          condition: NonNullable<Json>
          created_at: string
          id: string
          obligatoire: boolean
          offre_id: string
          source_document: string | null
          type_contrat: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          condition?: NonNullable<Json>
          created_at?: string
          id?: string
          obligatoire?: boolean
          offre_id: string
          source_document?: string | null
          type_contrat: string
          updated_at?: string
        }
        Update: {
          actif?: boolean
          condition?: NonNullable<Json>
          created_at?: string
          id?: string
          obligatoire?: boolean
          offre_id?: string
          source_document?: string | null
          type_contrat?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "offre_formulaire_contrats_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "offre_formulaire_contrats_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
        ]
      }
      offre_formulaire_documents: {
        Row: {
          actif: boolean
          categorie: string | null
          code: string
          condition: NonNullable<Json>
          created_at: string
          formats: string[]
          id: string
          libelle: string
          max_mb: number
          obligatoire: boolean
          offre_id: string
          ordre: number
          source_contractuelle: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          categorie?: string | null
          code: string
          condition?: NonNullable<Json>
          created_at?: string
          formats?: string[]
          id?: string
          libelle: string
          max_mb?: number
          obligatoire?: boolean
          offre_id: string
          ordre?: number
          source_contractuelle?: string | null
          updated_at?: string
        }
        Update: {
          actif?: boolean
          categorie?: string | null
          code?: string
          condition?: NonNullable<Json>
          created_at?: string
          formats?: string[]
          id?: string
          libelle?: string
          max_mb?: number
          obligatoire?: boolean
          offre_id?: string
          ordre?: number
          source_contractuelle?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "offre_formulaire_documents_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "offre_formulaire_documents_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
        ]
      }
      offre_formulaire_etapes: {
        Row: {
          actif: boolean
          code: string
          configuration: NonNullable<Json>
          created_at: string
          description: string | null
          id: string
          obligatoire: boolean
          offre_id: string
          ordre: number
          titre: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          code: string
          configuration?: NonNullable<Json>
          created_at?: string
          description?: string | null
          id?: string
          obligatoire?: boolean
          offre_id: string
          ordre: number
          titre: string
          updated_at?: string
        }
        Update: {
          actif?: boolean
          code?: string
          configuration?: NonNullable<Json>
          created_at?: string
          description?: string | null
          id?: string
          obligatoire?: boolean
          offre_id?: string
          ordre?: number
          titre?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "offre_formulaire_etapes_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "offre_formulaire_etapes_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
        ]
      }
      offres: {
        Row: {
          actif: boolean | null
          avantages: Json | null
          code: string
          contrat_accompagnement_requis: boolean
          contrat_acquisition_requis: boolean
          couleur: string | null
          created_at: string | null
          description: string | null
          duree_installation_mois: number
          duree_paiement_mois: number
          duree_production_ans: number
          famille_offre: string | null
          formule_code: string | null
          formule_nom: string | null
          formules_configuration: NonNullable<Json>
          gestion_type: string
          id: string
          mensualite_par_ha: number
          montant_cash_par_ha: number
          montant_pi_par_ha: number
          montant_total_par_ha: number
          necessite_cotitulaire: boolean
          necessite_foncier_client: boolean
          nom: string
          ordre: number | null
          paiement_apres_trouaison_par_ha: number | null
          paiement_signature_par_ha: number | null
          parcours_code: string | null
          pourcentage_revenus_reverses: number
          tranches_paiement: NonNullable<Json>
          type_offre: string | null
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          avantages?: Json | null
          code: string
          contrat_accompagnement_requis?: boolean
          contrat_acquisition_requis?: boolean
          couleur?: string | null
          created_at?: string | null
          description?: string | null
          duree_installation_mois?: number
          duree_paiement_mois?: number
          duree_production_ans?: number
          famille_offre?: string | null
          formule_code?: string | null
          formule_nom?: string | null
          formules_configuration?: NonNullable<Json>
          gestion_type?: string
          id?: string
          mensualite_par_ha?: number
          montant_cash_par_ha?: number
          montant_pi_par_ha?: number
          montant_total_par_ha?: number
          necessite_cotitulaire?: boolean
          necessite_foncier_client?: boolean
          nom: string
          ordre?: number | null
          paiement_apres_trouaison_par_ha?: number | null
          paiement_signature_par_ha?: number | null
          parcours_code?: string | null
          pourcentage_revenus_reverses?: number
          tranches_paiement?: NonNullable<Json>
          type_offre?: string | null
          updated_at?: string | null
        }
        Update: {
          actif?: boolean | null
          avantages?: Json | null
          code?: string
          contrat_accompagnement_requis?: boolean
          contrat_acquisition_requis?: boolean
          couleur?: string | null
          created_at?: string | null
          description?: string | null
          duree_installation_mois?: number
          duree_paiement_mois?: number
          duree_production_ans?: number
          famille_offre?: string | null
          formule_code?: string | null
          formule_nom?: string | null
          formules_configuration?: NonNullable<Json>
          gestion_type?: string
          id?: string
          mensualite_par_ha?: number
          montant_cash_par_ha?: number
          montant_pi_par_ha?: number
          montant_total_par_ha?: number
          necessite_cotitulaire?: boolean
          necessite_foncier_client?: boolean
          nom?: string
          ordre?: number | null
          paiement_apres_trouaison_par_ha?: number | null
          paiement_signature_par_ha?: number | null
          parcours_code?: string | null
          pourcentage_revenus_reverses?: number
          tranches_paiement?: NonNullable<Json>
          type_offre?: string | null
          updated_at?: string | null
        }
        Relationships: []
      }
      otp_codes: {
        Row: {
          attempts: number | null
          code: string
          created_at: string | null
          expires_at: string
          id: string
          telephone: string
          verified: boolean | null
        }
        ComputedFields: never
        Insert: {
          attempts?: number | null
          code: string
          created_at?: string | null
          expires_at: string
          id?: string
          telephone: string
          verified?: boolean | null
        }
        Update: {
          attempts?: number | null
          code?: string
          created_at?: string | null
          expires_at?: string
          id?: string
          telephone?: string
          verified?: boolean | null
        }
        Relationships: []
      }
      paiement_acquisition_allocations: {
        Row: {
          acquisition_id: string
          created_at: string
          id: string
          montant: number
          paiement_id: string
          type_paiement: string
        }
        ComputedFields: never
        Insert: {
          acquisition_id: string
          created_at?: string
          id?: string
          montant: number
          paiement_id: string
          type_paiement: string
        }
        Update: {
          acquisition_id?: string
          created_at?: string
          id?: string
          montant?: number
          paiement_id?: string
          type_paiement?: string
        }
        Relationships: [
          {
            foreignKeyName: "paiement_acquisition_allocations_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "paiement_acquisition_allocations_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
        ]
      }
      paiements: {
        Row: {
          acquisition_id: string | null
          aggregateur_paiement: string | null
          annee: number | null
          cancelled_at: string | null
          client_id: string | null
          created_at: string | null
          created_by: string | null
          date_echeance: string | null
          date_paiement: string | null
          date_upload_preuve: string | null
          date_validation: string | null
          est_paiement_initial: boolean
          fichier_preuve_url: string | null
          id: string
          id_transaction: string | null
          jours_couverts: number
          jours_retard: number
          kkiapay_transaction_id: string | null
          metadata: Json | null
          mode_paiement: string | null
          montant: number
          montant_paye: number | null
          montant_theorique: number | null
          notes: string | null
          numero_echeance: number | null
          observations: string | null
          operateur_mobile_money: string | null
          parcours: string
          periode_debut: string | null
          periode_fin: string | null
          phase: string | null
          plantation_id: string | null
          preuve_paiement_url: string | null
          reference: string | null
          refund_reason: string | null
          refund_requested_at: string | null
          refunded_at: string | null
          rejet_motif: string | null
          statut: string | null
          type_paiement: string | null
          type_preuve: string | null
          updated_at: string | null
          validation_comptable_at: string | null
          validation_comptable_par: string | null
          valide_par: string | null
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          aggregateur_paiement?: string | null
          annee?: number | null
          cancelled_at?: string | null
          client_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_echeance?: string | null
          date_paiement?: string | null
          date_upload_preuve?: string | null
          date_validation?: string | null
          est_paiement_initial?: boolean
          fichier_preuve_url?: string | null
          id?: string
          id_transaction?: string | null
          jours_couverts?: number
          jours_retard?: number
          kkiapay_transaction_id?: string | null
          metadata?: Json | null
          mode_paiement?: string | null
          montant?: number
          montant_paye?: number | null
          montant_theorique?: number | null
          notes?: string | null
          numero_echeance?: number | null
          observations?: string | null
          operateur_mobile_money?: string | null
          parcours?: string
          periode_debut?: string | null
          periode_fin?: string | null
          phase?: string | null
          plantation_id?: string | null
          preuve_paiement_url?: string | null
          reference?: string | null
          refund_reason?: string | null
          refund_requested_at?: string | null
          refunded_at?: string | null
          rejet_motif?: string | null
          statut?: string | null
          type_paiement?: string | null
          type_preuve?: string | null
          updated_at?: string | null
          validation_comptable_at?: string | null
          validation_comptable_par?: string | null
          valide_par?: string | null
        }
        Update: {
          acquisition_id?: string | null
          aggregateur_paiement?: string | null
          annee?: number | null
          cancelled_at?: string | null
          client_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_echeance?: string | null
          date_paiement?: string | null
          date_upload_preuve?: string | null
          date_validation?: string | null
          est_paiement_initial?: boolean
          fichier_preuve_url?: string | null
          id?: string
          id_transaction?: string | null
          jours_couverts?: number
          jours_retard?: number
          kkiapay_transaction_id?: string | null
          metadata?: Json | null
          mode_paiement?: string | null
          montant?: number
          montant_paye?: number | null
          montant_theorique?: number | null
          notes?: string | null
          numero_echeance?: number | null
          observations?: string | null
          operateur_mobile_money?: string | null
          parcours?: string
          periode_debut?: string | null
          periode_fin?: string | null
          phase?: string | null
          plantation_id?: string | null
          preuve_paiement_url?: string | null
          reference?: string | null
          refund_reason?: string | null
          refund_requested_at?: string | null
          refunded_at?: string | null
          rejet_motif?: string | null
          statut?: string | null
          type_paiement?: string | null
          type_preuve?: string | null
          updated_at?: string | null
          validation_comptable_at?: string | null
          validation_comptable_par?: string | null
          valide_par?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "paiements_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "paiements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "paiements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "paiements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "paiements_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
        ]
      }
      paiements_pi_psi: {
        Row: {
          alias_payeur: string
          created_at: string
          id: string
          montant_xof: number
          paiement_id: string | null
          reference_instruction_iso: string | null
          reference_ordre: string
          reponse_brute_json: NonNullable<Json>
          statut: string
          type_alias: string
          updated_at: string
          webhook_event_id: string | null
          webhook_signature_valid: boolean | null
        }
        ComputedFields: never
        Insert: {
          alias_payeur: string
          created_at?: string
          id?: string
          montant_xof: number
          paiement_id?: string | null
          reference_instruction_iso?: string | null
          reference_ordre: string
          reponse_brute_json?: NonNullable<Json>
          statut?: string
          type_alias: string
          updated_at?: string
          webhook_event_id?: string | null
          webhook_signature_valid?: boolean | null
        }
        Update: {
          alias_payeur?: string
          created_at?: string
          id?: string
          montant_xof?: number
          paiement_id?: string | null
          reference_instruction_iso?: string | null
          reference_ordre?: string
          reponse_brute_json?: NonNullable<Json>
          statut?: string
          type_alias?: string
          updated_at?: string
          webhook_event_id?: string | null
          webhook_signature_valid?: boolean | null
        }
        Relationships: [
          {
            foreignKeyName: "paiements_pi_psi_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
        ]
      }
      parametres_bonus_referencement: {
        Row: {
          actif: boolean
          id: boolean
          pourcentage_par_ha: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          id?: boolean
          pourcentage_par_ha?: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          actif?: boolean
          id?: boolean
          pourcentage_par_ha?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      parcelles: {
        Row: {
          archive_reason: string | null
          archived_at: string | null
          archived_by: string | null
          code_parc: string | null
          convention_id: string | null
          created_at: string | null
          created_by: string | null
          date_convention: string | null
          departement_id: string | null
          district_id: string | null
          domaine_id: string | null
          duree_convention: number | null
          id: string
          id_unique: string | null
          localisation_gps_lat: number | null
          localisation_gps_lng: number | null
          mode_surface: string
          nom: string | null
          notes: string | null
          plantation_date_activation: string | null
          plantation_densite_plants: number | null
          plantation_partagee_activee: boolean
          plantation_surface_cible_ha: number | null
          plantation_type_culture: string | null
          polygone_gps: Json | null
          proprietaire_id: string | null
          reference_convention: string | null
          region_id: string | null
          sous_prefecture_id: string | null
          statut: string | null
          surface_agricapital_ha: number
          surface_attribuee_ha: number
          surface_disponible_ha: number
          surface_proprietaire_ha: number
          surface_totale_ha: number
          updated_at: string | null
          updated_by: string | null
          village: string | null
          village_id: string | null
        }
        ComputedFields: never
        Insert: {
          archive_reason?: string | null
          archived_at?: string | null
          archived_by?: string | null
          code_parc?: string | null
          convention_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_convention?: string | null
          departement_id?: string | null
          district_id?: string | null
          domaine_id?: string | null
          duree_convention?: number | null
          id?: string
          id_unique?: string | null
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          mode_surface?: string
          nom?: string | null
          notes?: string | null
          plantation_date_activation?: string | null
          plantation_densite_plants?: number | null
          plantation_partagee_activee?: boolean
          plantation_surface_cible_ha?: number | null
          plantation_type_culture?: string | null
          polygone_gps?: Json | null
          proprietaire_id?: string | null
          reference_convention?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          surface_agricapital_ha?: number
          surface_attribuee_ha?: number
          surface_disponible_ha?: number
          surface_proprietaire_ha?: number
          surface_totale_ha?: number
          updated_at?: string | null
          updated_by?: string | null
          village?: string | null
          village_id?: string | null
        }
        Update: {
          archive_reason?: string | null
          archived_at?: string | null
          archived_by?: string | null
          code_parc?: string | null
          convention_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_convention?: string | null
          departement_id?: string | null
          district_id?: string | null
          domaine_id?: string | null
          duree_convention?: number | null
          id?: string
          id_unique?: string | null
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          mode_surface?: string
          nom?: string | null
          notes?: string | null
          plantation_date_activation?: string | null
          plantation_densite_plants?: number | null
          plantation_partagee_activee?: boolean
          plantation_surface_cible_ha?: number | null
          plantation_type_culture?: string | null
          polygone_gps?: Json | null
          proprietaire_id?: string | null
          reference_convention?: string | null
          region_id?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          surface_agricapital_ha?: number
          surface_attribuee_ha?: number
          surface_disponible_ha?: number
          surface_proprietaire_ha?: number
          surface_totale_ha?: number
          updated_at?: string | null
          updated_by?: string | null
          village?: string | null
          village_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "parcelles_convention_id_fkey"
            columns: ["convention_id"]
            isOneToOne: false
            referencedRelation: "conventions_foncieres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_domaine_id_fkey"
            columns: ["domaine_id"]
            isOneToOne: false
            referencedRelation: "domaines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parcelles_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      photos_plantation: {
        Row: {
          created_at: string
          date_prise: string
          description: string | null
          id: string
          phase: string | null
          plantation_id: string | null
          type_photo: string
          updated_at: string
          uploaded_by: string | null
          url: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          date_prise?: string
          description?: string | null
          id?: string
          phase?: string | null
          plantation_id?: string | null
          type_photo?: string
          updated_at?: string
          uploaded_by?: string | null
          url: string
        }
        Update: {
          created_at?: string
          date_prise?: string
          description?: string | null
          id?: string
          phase?: string | null
          plantation_id?: string | null
          type_photo?: string
          updated_at?: string
          uploaded_by?: string | null
          url?: string
        }
        Relationships: [
          {
            foreignKeyName: "photos_plantation_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "photos_plantation_uploaded_by_fkey"
            columns: ["uploaded_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      pipsi_gateway_config: {
        Row: {
          api_base_url: string | null
          api_key_secret_name: string
          enabled: boolean
          id: boolean
          merchant_id: string | null
          mtls_certificate_secret_name: string
          mtls_certificate_storage_path: string | null
          mtls_private_key_secret_name: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          api_base_url?: string | null
          api_key_secret_name?: string
          enabled?: boolean
          id?: boolean
          merchant_id?: string | null
          mtls_certificate_secret_name?: string
          mtls_certificate_storage_path?: string | null
          mtls_private_key_secret_name?: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          api_base_url?: string | null
          api_key_secret_name?: string
          enabled?: boolean
          id?: boolean
          merchant_id?: string | null
          mtls_certificate_secret_name?: string
          mtls_certificate_storage_path?: string | null
          mtls_private_key_secret_name?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      plantation_activations: {
        Row: {
          client_id: string
          created_at: string
          created_by: string | null
          date_activation: string
          id: string
          lot_id: string
          notes: string | null
          parcelle_id: string
          proprietaire_id: string
          statut: string
          surface_client_ha: number
          surface_proprietaire_ha: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          created_by?: string | null
          date_activation?: string
          id?: string
          lot_id: string
          notes?: string | null
          parcelle_id: string
          proprietaire_id: string
          statut?: string
          surface_client_ha: number
          surface_proprietaire_ha: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          client_id?: string
          created_at?: string
          created_by?: string | null
          date_activation?: string
          id?: string
          lot_id?: string
          notes?: string | null
          parcelle_id?: string
          proprietaire_id?: string
          statut?: string
          surface_client_ha?: number
          surface_proprietaire_ha?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "plantation_activations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantation_activations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "plantation_activations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "plantation_activations_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: true
            referencedRelation: "lots_hectares"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantation_activations_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantation_activations_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
        ]
      }
      plantations: {
        Row: {
          acquisition_id: string | null
          activation_id: string | null
          age_plants: number | null
          alerte_non_paiement: boolean | null
          alerte_visite_retard: boolean | null
          altitude: number | null
          beneficiaire_profile_id: string | null
          chef_village_nom: string | null
          chef_village_telephone: string | null
          client_id: string | null
          created_at: string | null
          created_by: string | null
          date_activation: string | null
          date_plantation: string | null
          date_signature_contrat: string | null
          densite_cible: number
          densite_plants: number | null
          departement_id: string | null
          derniere_visite: string | null
          district_id: string | null
          document_foncier_date_delivrance: string | null
          document_foncier_numero: string | null
          document_foncier_type: string | null
          id: string
          id_unique: string | null
          latitude: number | null
          localisation_distance_m: number | null
          localisation_gps_lat: number | null
          localisation_gps_lng: number | null
          localisation_reference_plantation_id: string | null
          localisation_source_url: string | null
          localite: string | null
          longitude: number | null
          lot_id: string | null
          lot_reference_group: string | null
          montant_mensualite: number | null
          montant_pi: number | null
          montant_pi_paye: number | null
          nom: string | null
          nom_plantation: string | null
          nombre_plants: number | null
          nombre_plants_mis_en_terre: number | null
          nombre_plants_prevus: number | null
          nombre_plants_remplaces: number
          notes: string | null
          notes_internes: string | null
          parcelle_id: string | null
          polygone_gps: Json | null
          prochaine_visite: string | null
          region_id: string | null
          role_attribution: string
          sous_prefecture_id: string | null
          statut: string | null
          statut_global: string | null
          superficie_activee: number | null
          superficie_ha: number | null
          surface_reellement_plantee: number | null
          taux_reussite: number | null
          type_culture: string | null
          updated_at: string | null
          updated_by: string | null
          variete: string | null
          village: string | null
          village_nom: string | null
        }
        ComputedFields: never
        Insert: {
          acquisition_id?: string | null
          activation_id?: string | null
          age_plants?: number | null
          alerte_non_paiement?: boolean | null
          alerte_visite_retard?: boolean | null
          altitude?: number | null
          beneficiaire_profile_id?: string | null
          chef_village_nom?: string | null
          chef_village_telephone?: string | null
          client_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_activation?: string | null
          date_plantation?: string | null
          date_signature_contrat?: string | null
          densite_cible?: number
          densite_plants?: number | null
          departement_id?: string | null
          derniere_visite?: string | null
          district_id?: string | null
          document_foncier_date_delivrance?: string | null
          document_foncier_numero?: string | null
          document_foncier_type?: string | null
          id?: string
          id_unique?: string | null
          latitude?: number | null
          localisation_distance_m?: number | null
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          localisation_reference_plantation_id?: string | null
          localisation_source_url?: string | null
          localite?: string | null
          longitude?: number | null
          lot_id?: string | null
          lot_reference_group?: string | null
          montant_mensualite?: number | null
          montant_pi?: number | null
          montant_pi_paye?: number | null
          nom?: string | null
          nom_plantation?: string | null
          nombre_plants?: number | null
          nombre_plants_mis_en_terre?: number | null
          nombre_plants_prevus?: number | null
          nombre_plants_remplaces?: number
          notes?: string | null
          notes_internes?: string | null
          parcelle_id?: string | null
          polygone_gps?: Json | null
          prochaine_visite?: string | null
          region_id?: string | null
          role_attribution?: string
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_global?: string | null
          superficie_activee?: number | null
          superficie_ha?: number | null
          surface_reellement_plantee?: number | null
          taux_reussite?: number | null
          type_culture?: string | null
          updated_at?: string | null
          updated_by?: string | null
          variete?: string | null
          village?: string | null
          village_nom?: string | null
        }
        Update: {
          acquisition_id?: string | null
          activation_id?: string | null
          age_plants?: number | null
          alerte_non_paiement?: boolean | null
          alerte_visite_retard?: boolean | null
          altitude?: number | null
          beneficiaire_profile_id?: string | null
          chef_village_nom?: string | null
          chef_village_telephone?: string | null
          client_id?: string | null
          created_at?: string | null
          created_by?: string | null
          date_activation?: string | null
          date_plantation?: string | null
          date_signature_contrat?: string | null
          densite_cible?: number
          densite_plants?: number | null
          departement_id?: string | null
          derniere_visite?: string | null
          district_id?: string | null
          document_foncier_date_delivrance?: string | null
          document_foncier_numero?: string | null
          document_foncier_type?: string | null
          id?: string
          id_unique?: string | null
          latitude?: number | null
          localisation_distance_m?: number | null
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          localisation_reference_plantation_id?: string | null
          localisation_source_url?: string | null
          localite?: string | null
          longitude?: number | null
          lot_id?: string | null
          lot_reference_group?: string | null
          montant_mensualite?: number | null
          montant_pi?: number | null
          montant_pi_paye?: number | null
          nom?: string | null
          nom_plantation?: string | null
          nombre_plants?: number | null
          nombre_plants_mis_en_terre?: number | null
          nombre_plants_prevus?: number | null
          nombre_plants_remplaces?: number
          notes?: string | null
          notes_internes?: string | null
          parcelle_id?: string | null
          polygone_gps?: Json | null
          prochaine_visite?: string | null
          region_id?: string | null
          role_attribution?: string
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_global?: string | null
          superficie_activee?: number | null
          superficie_ha?: number | null
          surface_reellement_plantee?: number | null
          taux_reussite?: number | null
          type_culture?: string | null
          updated_at?: string | null
          updated_by?: string | null
          variete?: string | null
          village?: string | null
          village_nom?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "plantations_acquisition_id_fkey"
            columns: ["acquisition_id"]
            isOneToOne: false
            referencedRelation: "acquisitions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "plantations_beneficiaire_profile_id_fkey"
            columns: ["beneficiaire_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "plantations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "plantations_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "plantations_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_localisation_reference_plantation_id_fkey"
            columns: ["localisation_reference_plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_lot_id_fkey"
            columns: ["lot_id"]
            isOneToOne: false
            referencedRelation: "lots_hectares"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_parcelle_id_fkey"
            columns: ["parcelle_id"]
            isOneToOne: false
            referencedRelation: "parcelles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plantations_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      portail_messages: {
        Row: {
          auteur_nom: string | null
          auteur_type: string
          auteur_user_id: string | null
          client_id: string
          created_at: string
          deleted_at: string | null
          edited_at: string | null
          id: string
          lu: boolean
          lu_at: string | null
          message: string
          piece_jointe_bucket: string | null
          piece_jointe_nom: string | null
          piece_jointe_taille: number | null
          piece_jointe_type: string | null
          piece_jointe_url: string | null
          plantation_id: string | null
          recu_at: string
        }
        ComputedFields: never
        Insert: {
          auteur_nom?: string | null
          auteur_type?: string
          auteur_user_id?: string | null
          client_id: string
          created_at?: string
          deleted_at?: string | null
          edited_at?: string | null
          id?: string
          lu?: boolean
          lu_at?: string | null
          message: string
          piece_jointe_bucket?: string | null
          piece_jointe_nom?: string | null
          piece_jointe_taille?: number | null
          piece_jointe_type?: string | null
          piece_jointe_url?: string | null
          plantation_id?: string | null
          recu_at?: string
        }
        Update: {
          auteur_nom?: string | null
          auteur_type?: string
          auteur_user_id?: string | null
          client_id?: string
          created_at?: string
          deleted_at?: string | null
          edited_at?: string | null
          id?: string
          lu?: boolean
          lu_at?: string | null
          message?: string
          piece_jointe_bucket?: string | null
          piece_jointe_nom?: string | null
          piece_jointe_taille?: number | null
          piece_jointe_type?: string | null
          piece_jointe_url?: string | null
          plantation_id?: string | null
          recu_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "portail_messages_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portail_messages_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "portail_messages_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "portail_messages_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
        ]
      }
      portail_notifications: {
        Row: {
          client_id: string
          created_at: string
          data: NonNullable<Json>
          dedupe_key: string
          id: string
          message: string
          message_id: string | null
          read: boolean
          title: string
          type: string
        }
        ComputedFields: never
        Insert: {
          client_id: string
          created_at?: string
          data?: NonNullable<Json>
          dedupe_key: string
          id?: string
          message: string
          message_id?: string | null
          read?: boolean
          title: string
          type?: string
        }
        Update: {
          client_id?: string
          created_at?: string
          data?: NonNullable<Json>
          dedupe_key?: string
          id?: string
          message?: string
          message_id?: string | null
          read?: boolean
          title?: string
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "portail_notifications_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portail_notifications_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "portail_notifications_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "portail_notifications_message_id_fkey"
            columns: ["message_id"]
            isOneToOne: false
            referencedRelation: "portail_messages"
            referencedColumns: ["id"]
          },
        ]
      }
      portail_support_requests: {
        Row: {
          assigne_a: string | null
          canal: string
          client_id: string | null
          created_at: string
          id: string
          message: string
          nom_complet: string
          objet: string
          resolved_at: string | null
          statut: string
          telephone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigne_a?: string | null
          canal?: string
          client_id?: string | null
          created_at?: string
          id?: string
          message: string
          nom_complet: string
          objet?: string
          resolved_at?: string | null
          statut?: string
          telephone: string
          updated_at?: string
        }
        Update: {
          assigne_a?: string | null
          canal?: string
          client_id?: string | null
          created_at?: string
          id?: string
          message?: string
          nom_complet?: string
          objet?: string
          resolved_at?: string | null
          statut?: string
          telephone?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "portail_support_requests_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portail_support_requests_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "portail_support_requests_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      portefeuille_versement_lignes: {
        Row: {
          commission_id: string
          created_at: string
          id: string
          montant: number
          versement_id: string
        }
        ComputedFields: never
        Insert: {
          commission_id: string
          created_at?: string
          id?: string
          montant?: number
          versement_id: string
        }
        Update: {
          commission_id?: string
          created_at?: string
          id?: string
          montant?: number
          versement_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "portefeuille_versement_lignes_commission_id_fkey"
            columns: ["commission_id"]
            isOneToOne: false
            referencedRelation: "commissions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versement_lignes_commission_id_fkey"
            columns: ["commission_id"]
            isOneToOne: false
            referencedRelation: "v_portefeuille_commissions"
            referencedColumns: ["commission_id"]
          },
          {
            foreignKeyName: "portefeuille_versement_lignes_versement_id_fkey"
            columns: ["versement_id"]
            isOneToOne: false
            referencedRelation: "portefeuille_versements"
            referencedColumns: ["id"]
          },
        ]
      }
      portefeuille_versement_paiements: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          mode_paiement: string
          montant: number
          preuve_paiement_url: string | null
          reference: string | null
          versement_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          mode_paiement: string
          montant: number
          preuve_paiement_url?: string | null
          reference?: string | null
          versement_id: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          mode_paiement?: string
          montant?: number
          preuve_paiement_url?: string | null
          reference?: string | null
          versement_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "portefeuille_versement_paiements_versement_id_fkey"
            columns: ["versement_id"]
            isOneToOne: false
            referencedRelation: "portefeuille_versements"
            referencedColumns: ["id"]
          },
        ]
      }
      portefeuille_versements: {
        Row: {
          created_at: string
          created_by: string | null
          date_paiement: string | null
          date_validation: string | null
          id: string
          mode_paiement: string | null
          montant_brut: number
          montant_paye: number
          notes: string | null
          paye_par: string | null
          periode_debut: string
          periode_fin: string
          preuve_paiement_url: string | null
          profile_id: string
          reference: string | null
          statut: string
          updated_at: string
          valide_par: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          date_paiement?: string | null
          date_validation?: string | null
          id?: string
          mode_paiement?: string | null
          montant_brut?: number
          montant_paye?: number
          notes?: string | null
          paye_par?: string | null
          periode_debut: string
          periode_fin: string
          preuve_paiement_url?: string | null
          profile_id: string
          reference?: string | null
          statut?: string
          updated_at?: string
          valide_par?: string | null
        }
        Update: {
          created_at?: string
          created_by?: string | null
          date_paiement?: string | null
          date_validation?: string | null
          id?: string
          mode_paiement?: string | null
          montant_brut?: number
          montant_paye?: number
          notes?: string | null
          paye_par?: string | null
          periode_debut?: string
          periode_fin?: string
          preuve_paiement_url?: string | null
          profile_id?: string
          reference?: string | null
          statut?: string
          updated_at?: string
          valide_par?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_paye_par_fkey"
            columns: ["paye_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "portefeuille_versements_valide_par_fkey"
            columns: ["valide_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      portefeuilles: {
        Row: {
          created_at: string | null
          dernier_versement_date: string | null
          dernier_versement_montant: number | null
          id: string
          solde_commissions: number | null
          total_gagne: number | null
          total_retire: number | null
          total_verse: number
          updated_at: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          dernier_versement_date?: string | null
          dernier_versement_montant?: number | null
          id?: string
          solde_commissions?: number | null
          total_gagne?: number | null
          total_retire?: number | null
          total_verse?: number
          updated_at?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string | null
          dernier_versement_date?: string | null
          dernier_versement_montant?: number | null
          id?: string
          solde_commissions?: number | null
          total_gagne?: number | null
          total_retire?: number | null
          total_verse?: number
          updated_at?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      profiles: {
        Row: {
          actif: boolean | null
          adresse_mail_secondaire: string | null
          contact_urgence_email: string | null
          contact_urgence_nom: string | null
          contact_urgence_photo_url: string | null
          contact_urgence_prenom: string | null
          contact_urgence_telephone1: string | null
          contact_urgence_telephone1_indicatif: string | null
          contact_urgence_telephone1_local: string | null
          contact_urgence_telephone2: string | null
          contact_urgence_telephone2_indicatif: string | null
          contact_urgence_telephone2_local: string | null
          created_at: string | null
          date_delivrance_piece_identite: string | null
          date_naissance: string | null
          departement: string | null
          district_id: string | null
          email: string | null
          equipe_id: string | null
          genre: string | null
          id: string
          lieu_naissance: string | null
          mail_reply_body: string | null
          mail_reply_subject: string | null
          mail_signature_email: string | null
          mail_signature_name: string | null
          mail_signature_phone: string | null
          mail_signature_position: string | null
          nom: string | null
          nom_complet: string
          numero_piece_identite: string | null
          ocr_identity_data: NonNullable<Json>
          password_change_required: boolean
          photo_url: string | null
          piece_identite_page_principale_url: string | null
          piece_identite_recto_url: string | null
          piece_identite_url: string | null
          piece_identite_verso_url: string | null
          poste: string | null
          prenoms: string | null
          quartier: string | null
          recruteur_user_id: string | null
          region_id: string | null
          relation_rh: string | null
          salaire_base: number | null
          taux_commission: number | null
          telephone: string | null
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_principal_whatsapp: boolean
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          telephone_secondaire_whatsapp: boolean
          telephone_secondaire_whatsapp_numero: string | null
          telephone_whatsapp: boolean
          type_compte: string
          type_piece_identite: string | null
          updated_at: string | null
          user_id: string | null
          username: string | null
          ville: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          adresse_mail_secondaire?: string | null
          contact_urgence_email?: string | null
          contact_urgence_nom?: string | null
          contact_urgence_photo_url?: string | null
          contact_urgence_prenom?: string | null
          contact_urgence_telephone1?: string | null
          contact_urgence_telephone1_indicatif?: string | null
          contact_urgence_telephone1_local?: string | null
          contact_urgence_telephone2?: string | null
          contact_urgence_telephone2_indicatif?: string | null
          contact_urgence_telephone2_local?: string | null
          created_at?: string | null
          date_delivrance_piece_identite?: string | null
          date_naissance?: string | null
          departement?: string | null
          district_id?: string | null
          email?: string | null
          equipe_id?: string | null
          genre?: string | null
          id?: string
          lieu_naissance?: string | null
          mail_reply_body?: string | null
          mail_reply_subject?: string | null
          mail_signature_email?: string | null
          mail_signature_name?: string | null
          mail_signature_phone?: string | null
          mail_signature_position?: string | null
          nom?: string | null
          nom_complet: string
          numero_piece_identite?: string | null
          ocr_identity_data?: NonNullable<Json>
          password_change_required?: boolean
          photo_url?: string | null
          piece_identite_page_principale_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_url?: string | null
          piece_identite_verso_url?: string | null
          poste?: string | null
          prenoms?: string | null
          quartier?: string | null
          recruteur_user_id?: string | null
          region_id?: string | null
          relation_rh?: string | null
          salaire_base?: number | null
          taux_commission?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_principal_whatsapp?: boolean
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          telephone_secondaire_whatsapp?: boolean
          telephone_secondaire_whatsapp_numero?: string | null
          telephone_whatsapp?: boolean
          type_compte?: string
          type_piece_identite?: string | null
          updated_at?: string | null
          user_id?: string | null
          username?: string | null
          ville?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          actif?: boolean | null
          adresse_mail_secondaire?: string | null
          contact_urgence_email?: string | null
          contact_urgence_nom?: string | null
          contact_urgence_photo_url?: string | null
          contact_urgence_prenom?: string | null
          contact_urgence_telephone1?: string | null
          contact_urgence_telephone1_indicatif?: string | null
          contact_urgence_telephone1_local?: string | null
          contact_urgence_telephone2?: string | null
          contact_urgence_telephone2_indicatif?: string | null
          contact_urgence_telephone2_local?: string | null
          created_at?: string | null
          date_delivrance_piece_identite?: string | null
          date_naissance?: string | null
          departement?: string | null
          district_id?: string | null
          email?: string | null
          equipe_id?: string | null
          genre?: string | null
          id?: string
          lieu_naissance?: string | null
          mail_reply_body?: string | null
          mail_reply_subject?: string | null
          mail_signature_email?: string | null
          mail_signature_name?: string | null
          mail_signature_phone?: string | null
          mail_signature_position?: string | null
          nom?: string | null
          nom_complet?: string
          numero_piece_identite?: string | null
          ocr_identity_data?: NonNullable<Json>
          password_change_required?: boolean
          photo_url?: string | null
          piece_identite_page_principale_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_url?: string | null
          piece_identite_verso_url?: string | null
          poste?: string | null
          prenoms?: string | null
          quartier?: string | null
          recruteur_user_id?: string | null
          region_id?: string | null
          relation_rh?: string | null
          salaire_base?: number | null
          taux_commission?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_principal_whatsapp?: boolean
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          telephone_secondaire_whatsapp?: boolean
          telephone_secondaire_whatsapp_numero?: string | null
          telephone_whatsapp?: boolean
          type_compte?: string
          type_piece_identite?: string | null
          updated_at?: string | null
          user_id?: string | null
          username?: string | null
          ville?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "profiles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
        ]
      }
      promotions: {
        Row: {
          active: boolean | null
          applique_toutes_offres: boolean | null
          arrondi_mensualite: number
          cible: string
          code: string | null
          created_at: string | null
          date_debut: string
          date_fin: string
          description: string | null
          id: string
          montant_fixe_reduction: number | null
          nom: string
          offre_ids: Json | null
          pourcentage_reduction: number | null
          surface_min_ha: number
          type_promotion: string
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean | null
          applique_toutes_offres?: boolean | null
          arrondi_mensualite?: number
          cible?: string
          code?: string | null
          created_at?: string | null
          date_debut: string
          date_fin: string
          description?: string | null
          id?: string
          montant_fixe_reduction?: number | null
          nom: string
          offre_ids?: Json | null
          pourcentage_reduction?: number | null
          surface_min_ha?: number
          type_promotion?: string
          updated_at?: string | null
        }
        Update: {
          active?: boolean | null
          applique_toutes_offres?: boolean | null
          arrondi_mensualite?: number
          cible?: string
          code?: string | null
          created_at?: string | null
          date_debut?: string
          date_fin?: string
          description?: string | null
          id?: string
          montant_fixe_reduction?: number | null
          nom?: string
          offre_ids?: Json | null
          pourcentage_reduction?: number | null
          surface_min_ha?: number
          type_promotion?: string
          updated_at?: string | null
        }
        Relationships: []
      }
      proprietaires_terres: {
        Row: {
          campement_id: string | null
          caution_par_ha: number | null
          caution_totale: number | null
          civilite: string | null
          co_titulaire_lien: string | null
          co_titulaire_nom: string | null
          co_titulaire_numero_piece: string | null
          co_titulaire_piece: string | null
          co_titulaire_telephone: string | null
          co_titulaire_telephone_indicatif: string | null
          co_titulaire_telephone_local: string | null
          co_titulaire_type: string | null
          coordonnees_gps: string | null
          created_at: string | null
          created_by: string | null
          croquis_joint: boolean | null
          date_delivrance_piece: string | null
          date_naissance: string | null
          denomination_sociale: string | null
          departement_id: string | null
          district_id: string | null
          email: string | null
          fichier_piece_recto_url: string | null
          fichier_piece_verso_url: string | null
          forme_juridique_code: string | null
          id: string
          id_unique: string | null
          leader_communautaire_nom: string | null
          leader_communautaire_qualite: string | null
          lieu_naissance: string | null
          lieu_residence: string | null
          limites_est: string | null
          limites_nord: string | null
          limites_ouest: string | null
          limites_sud: string | null
          nature_organisation_code: string | null
          nom: string
          nom_complet: string | null
          nom_mere: string | null
          nom_pere: string | null
          nom_representant: string | null
          nombre_lots_agricapital: number
          nombre_membres: number | null
          nombre_parcelles: number | null
          notes: string | null
          numero_enregistrement: string | null
          numero_piece: string | null
          part_agricapital_ha: number | null
          part_agricapital_pct: number | null
          part_proprietaire_ha: number | null
          part_proprietaire_pct: number | null
          photo_profil_url: string | null
          prenoms: string | null
          president_cvgfr_nom: string | null
          president_cvgfr_qualite: string | null
          reference_cadastrale: string | null
          region_id: string | null
          representant_agricapital_nom: string | null
          representant_agricapital_qualite: string | null
          responsable_legal_nom: string | null
          responsable_legal_prenoms: string | null
          responsable_legal_telephone: string | null
          servitudes: string | null
          sous_prefecture_id: string | null
          statut: string | null
          statut_foncier: string | null
          surface_campagne_ha: number | null
          surface_totale_declaree_ha: number | null
          surface_totale_ha: number | null
          telephone: string | null
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          temoin_2_nom: string | null
          temoin_2_qualite: string | null
          temoin_proprietaire_nom: string | null
          temoin_proprietaire_qualite: string | null
          type_personne: string
          type_piece: string | null
          type_proprietaire: string | null
          updated_at: string | null
          updated_by: string | null
          validated_at: string | null
          validated_by: string | null
          validation_notes: string | null
          validation_statut: string
          village: string | null
          village_id: string | null
          voisin_1_cote: string | null
          voisin_1_nom: string | null
          voisin_2_cote: string | null
          voisin_2_nom: string | null
          voisin_3_cote: string | null
          voisin_3_nom: string | null
          voisin_4_cote: string | null
          voisin_4_nom: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          campement_id?: string | null
          caution_par_ha?: number | null
          caution_totale?: number | null
          civilite?: string | null
          co_titulaire_lien?: string | null
          co_titulaire_nom?: string | null
          co_titulaire_numero_piece?: string | null
          co_titulaire_piece?: string | null
          co_titulaire_telephone?: string | null
          co_titulaire_telephone_indicatif?: string | null
          co_titulaire_telephone_local?: string | null
          co_titulaire_type?: string | null
          coordonnees_gps?: string | null
          created_at?: string | null
          created_by?: string | null
          croquis_joint?: boolean | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          fichier_piece_recto_url?: string | null
          fichier_piece_verso_url?: string | null
          forme_juridique_code?: string | null
          id?: string
          id_unique?: string | null
          leader_communautaire_nom?: string | null
          leader_communautaire_qualite?: string | null
          lieu_naissance?: string | null
          lieu_residence?: string | null
          limites_est?: string | null
          limites_nord?: string | null
          limites_ouest?: string | null
          limites_sud?: string | null
          nature_organisation_code?: string | null
          nom: string
          nom_complet?: string | null
          nom_mere?: string | null
          nom_pere?: string | null
          nom_representant?: string | null
          nombre_lots_agricapital?: number
          nombre_membres?: number | null
          nombre_parcelles?: number | null
          notes?: string | null
          numero_enregistrement?: string | null
          numero_piece?: string | null
          part_agricapital_ha?: number | null
          part_agricapital_pct?: number | null
          part_proprietaire_ha?: number | null
          part_proprietaire_pct?: number | null
          photo_profil_url?: string | null
          prenoms?: string | null
          president_cvgfr_nom?: string | null
          president_cvgfr_qualite?: string | null
          reference_cadastrale?: string | null
          region_id?: string | null
          representant_agricapital_nom?: string | null
          representant_agricapital_qualite?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          servitudes?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_foncier?: string | null
          surface_campagne_ha?: number | null
          surface_totale_declaree_ha?: number | null
          surface_totale_ha?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          temoin_2_nom?: string | null
          temoin_2_qualite?: string | null
          temoin_proprietaire_nom?: string | null
          temoin_proprietaire_qualite?: string | null
          type_personne?: string
          type_piece?: string | null
          type_proprietaire?: string | null
          updated_at?: string | null
          updated_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
          validation_notes?: string | null
          validation_statut?: string
          village?: string | null
          village_id?: string | null
          voisin_1_cote?: string | null
          voisin_1_nom?: string | null
          voisin_2_cote?: string | null
          voisin_2_nom?: string | null
          voisin_3_cote?: string | null
          voisin_3_nom?: string | null
          voisin_4_cote?: string | null
          voisin_4_nom?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          campement_id?: string | null
          caution_par_ha?: number | null
          caution_totale?: number | null
          civilite?: string | null
          co_titulaire_lien?: string | null
          co_titulaire_nom?: string | null
          co_titulaire_numero_piece?: string | null
          co_titulaire_piece?: string | null
          co_titulaire_telephone?: string | null
          co_titulaire_telephone_indicatif?: string | null
          co_titulaire_telephone_local?: string | null
          co_titulaire_type?: string | null
          coordonnees_gps?: string | null
          created_at?: string | null
          created_by?: string | null
          croquis_joint?: boolean | null
          date_delivrance_piece?: string | null
          date_naissance?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          district_id?: string | null
          email?: string | null
          fichier_piece_recto_url?: string | null
          fichier_piece_verso_url?: string | null
          forme_juridique_code?: string | null
          id?: string
          id_unique?: string | null
          leader_communautaire_nom?: string | null
          leader_communautaire_qualite?: string | null
          lieu_naissance?: string | null
          lieu_residence?: string | null
          limites_est?: string | null
          limites_nord?: string | null
          limites_ouest?: string | null
          limites_sud?: string | null
          nature_organisation_code?: string | null
          nom?: string
          nom_complet?: string | null
          nom_mere?: string | null
          nom_pere?: string | null
          nom_representant?: string | null
          nombre_lots_agricapital?: number
          nombre_membres?: number | null
          nombre_parcelles?: number | null
          notes?: string | null
          numero_enregistrement?: string | null
          numero_piece?: string | null
          part_agricapital_ha?: number | null
          part_agricapital_pct?: number | null
          part_proprietaire_ha?: number | null
          part_proprietaire_pct?: number | null
          photo_profil_url?: string | null
          prenoms?: string | null
          president_cvgfr_nom?: string | null
          president_cvgfr_qualite?: string | null
          reference_cadastrale?: string | null
          region_id?: string | null
          representant_agricapital_nom?: string | null
          representant_agricapital_qualite?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          servitudes?: string | null
          sous_prefecture_id?: string | null
          statut?: string | null
          statut_foncier?: string | null
          surface_campagne_ha?: number | null
          surface_totale_declaree_ha?: number | null
          surface_totale_ha?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          temoin_2_nom?: string | null
          temoin_2_qualite?: string | null
          temoin_proprietaire_nom?: string | null
          temoin_proprietaire_qualite?: string | null
          type_personne?: string
          type_piece?: string | null
          type_proprietaire?: string | null
          updated_at?: string | null
          updated_by?: string | null
          validated_at?: string | null
          validated_by?: string | null
          validation_notes?: string | null
          validation_statut?: string
          village?: string | null
          village_id?: string | null
          voisin_1_cote?: string | null
          voisin_1_nom?: string | null
          voisin_2_cote?: string | null
          voisin_2_nom?: string | null
          voisin_3_cote?: string | null
          voisin_3_nom?: string | null
          voisin_4_cote?: string | null
          voisin_4_nom?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "proprietaires_terres_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_campement_id_fkey"
            columns: ["campement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_campements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "proprietaires_terres_village_id_fkey"
            columns: ["village_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      prospects: {
        Row: {
          assigned_to: string | null
          campement_id: string | null
          campement_quartier: string | null
          civilite: string | null
          client_id: string | null
          commentaire: string | null
          converted_client_at: string | null
          created_at: string
          created_by: string | null
          creneau_prefere: string | null
          date_contact_souhaitee: string | null
          delai_demarrage: string | null
          denomination_sociale: string | null
          departement_id: string | null
          dispose_terrain: boolean
          district_id: string | null
          email: string | null
          forme_juridique_code: string | null
          formule_code: string | null
          id: string
          id_unique: string | null
          lead_id: string | null
          lieu_residence: string | null
          localite: string | null
          metadata: NonNullable<Json>
          mode_contact_prefere: string | null
          nature_organisation_code: string | null
          nom: string
          nom_complet: string | null
          nombre_membres: number | null
          numero_enregistrement: string | null
          offre_code: string | null
          prenoms: string
          prochaine_relance_at: string | null
          proprietaire_id: string | null
          region_id: string | null
          region_residence: string | null
          responsable_legal_nom: string | null
          responsable_legal_prenoms: string | null
          responsable_legal_telephone: string | null
          source: string
          sous_prefecture_id: string | null
          statut: string
          superficie_a_valoriser_ha: number | null
          superficie_disponible_ha: number | null
          superficie_souhaitee_ha: number | null
          telephone: string
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          type_lead: string
          type_personne: string
          updated_at: string
          village_id: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          campement_id?: string | null
          campement_quartier?: string | null
          civilite?: string | null
          client_id?: string | null
          commentaire?: string | null
          converted_client_at?: string | null
          created_at?: string
          created_by?: string | null
          creneau_prefere?: string | null
          date_contact_souhaitee?: string | null
          delai_demarrage?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          dispose_terrain?: boolean
          district_id?: string | null
          email?: string | null
          forme_juridique_code?: string | null
          formule_code?: string | null
          id?: string
          id_unique?: string | null
          lead_id?: string | null
          lieu_residence?: string | null
          localite?: string | null
          metadata?: NonNullable<Json>
          mode_contact_prefere?: string | null
          nature_organisation_code?: string | null
          nom: string
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          offre_code?: string | null
          prenoms: string
          prochaine_relance_at?: string | null
          proprietaire_id?: string | null
          region_id?: string | null
          region_residence?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          source: string
          sous_prefecture_id?: string | null
          statut?: string
          superficie_a_valoriser_ha?: number | null
          superficie_disponible_ha?: number | null
          superficie_souhaitee_ha?: number | null
          telephone: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          type_lead?: string
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          assigned_to?: string | null
          campement_id?: string | null
          campement_quartier?: string | null
          civilite?: string | null
          client_id?: string | null
          commentaire?: string | null
          converted_client_at?: string | null
          created_at?: string
          created_by?: string | null
          creneau_prefere?: string | null
          date_contact_souhaitee?: string | null
          delai_demarrage?: string | null
          denomination_sociale?: string | null
          departement_id?: string | null
          dispose_terrain?: boolean
          district_id?: string | null
          email?: string | null
          forme_juridique_code?: string | null
          formule_code?: string | null
          id?: string
          id_unique?: string | null
          lead_id?: string | null
          lieu_residence?: string | null
          localite?: string | null
          metadata?: NonNullable<Json>
          mode_contact_prefere?: string | null
          nature_organisation_code?: string | null
          nom?: string
          nom_complet?: string | null
          nombre_membres?: number | null
          numero_enregistrement?: string | null
          offre_code?: string | null
          prenoms?: string
          prochaine_relance_at?: string | null
          proprietaire_id?: string | null
          region_id?: string | null
          region_residence?: string | null
          responsable_legal_nom?: string | null
          responsable_legal_prenoms?: string | null
          responsable_legal_telephone?: string | null
          source?: string
          sous_prefecture_id?: string | null
          statut?: string
          superficie_a_valoriser_ha?: number | null
          superficie_disponible_ha?: number | null
          superficie_souhaitee_ha?: number | null
          telephone?: string
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          type_lead?: string
          type_personne?: string
          updated_at?: string
          village_id?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "prospects_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "prospects_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "prospects_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "prospects_lead_id_fkey"
            columns: ["lead_id"]
            isOneToOne: true
            referencedRelation: "leads"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "prospects_proprietaire_id_fkey"
            columns: ["proprietaire_id"]
            isOneToOne: false
            referencedRelation: "proprietaires_terres"
            referencedColumns: ["id"]
          },
        ]
      }
      public_client_intakes: {
        Row: {
          client_payload: NonNullable<Json>
          commercial_id: string | null
          commercial_phone: string
          commercial_resolution_status: string
          converted_client_id: string | null
          created_at: string
          id: string
          metadata: NonNullable<Json>
          reference: string
          referrer_client_id: string | null
          referrer_snapshot: NonNullable<Json>
          review_notes: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          submitted_at: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          client_payload?: NonNullable<Json>
          commercial_id?: string | null
          commercial_phone: string
          commercial_resolution_status?: string
          converted_client_id?: string | null
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          reference?: string
          referrer_client_id?: string | null
          referrer_snapshot?: NonNullable<Json>
          review_notes?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          submitted_at?: string
          updated_at?: string
        }
        Update: {
          client_payload?: NonNullable<Json>
          commercial_id?: string | null
          commercial_phone?: string
          commercial_resolution_status?: string
          converted_client_id?: string | null
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          reference?: string
          referrer_client_id?: string | null
          referrer_snapshot?: NonNullable<Json>
          review_notes?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          submitted_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "public_client_intakes_converted_client_id_fkey"
            columns: ["converted_client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "public_client_intakes_converted_client_id_fkey"
            columns: ["converted_client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "public_client_intakes_converted_client_id_fkey"
            columns: ["converted_client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "public_client_intakes_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "public_client_intakes_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "public_client_intakes_referrer_client_id_fkey"
            columns: ["referrer_client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      public_intake_system_user: {
        Row: {
          created_at: string
          singleton: boolean
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          singleton?: boolean
          user_id: string
        }
        Update: {
          created_at?: string
          singleton?: boolean
          user_id?: string
        }
        Relationships: []
      }
      push_subscriptions: {
        Row: {
          active: boolean
          auth: string
          client_id: string | null
          content_encoding: string
          created_at: string
          endpoint: string
          id: string
          last_seen_at: string
          p256dh: string
          updated_at: string
          user_agent: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          auth: string
          client_id?: string | null
          content_encoding?: string
          created_at?: string
          endpoint: string
          id?: string
          last_seen_at?: string
          p256dh: string
          updated_at?: string
          user_agent?: string | null
          user_id?: string | null
        }
        Update: {
          active?: boolean
          auth?: string
          client_id?: string | null
          content_encoding?: string
          created_at?: string
          endpoint?: string
          id?: string
          last_seen_at?: string
          p256dh?: string
          updated_at?: string
          user_agent?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "push_subscriptions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "push_subscriptions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "push_subscriptions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      rapports_visites_medias: {
        Row: {
          client_visible: boolean
          created_at: string
          created_by: string | null
          description: string | null
          id: string
          media_type: string
          mime_type: string | null
          nom_fichier: string | null
          plantation_id: string
          rapport_id: string
          storage_path: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          client_visible?: boolean
          created_at?: string
          created_by?: string | null
          description?: string | null
          id?: string
          media_type: string
          mime_type?: string | null
          nom_fichier?: string | null
          plantation_id: string
          rapport_id: string
          storage_path: string
          updated_at?: string
        }
        Update: {
          client_visible?: boolean
          created_at?: string
          created_by?: string | null
          description?: string | null
          id?: string
          media_type?: string
          mime_type?: string | null
          nom_fichier?: string | null
          plantation_id?: string
          rapport_id?: string
          storage_path?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_medias_rapport_id_fkey"
            columns: ["rapport_id"]
            isOneToOne: false
            referencedRelation: "rapports_visites_techniques"
            referencedColumns: ["id"]
          },
        ]
      }
      rapports_visites_techniques: {
        Row: {
          agent_technique_id: string | null
          client_id: string | null
          client_visible: boolean
          constat: string | null
          contenu_client: string | null
          created_at: string
          created_by: string | null
          date_visite: string
          equipe_id: string | null
          etat_plantation: string | null
          id: string
          localisation_gps_lat: number | null
          localisation_gps_lng: number | null
          observations: string | null
          plantation_id: string
          prochaine_intervention: string | null
          recommandations: string | null
          statut: string
          ticket_id: string | null
          travaux_realises: string | null
          type_visite: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          agent_technique_id?: string | null
          client_id?: string | null
          client_visible?: boolean
          constat?: string | null
          contenu_client?: string | null
          created_at?: string
          created_by?: string | null
          date_visite?: string
          equipe_id?: string | null
          etat_plantation?: string | null
          id?: string
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          observations?: string | null
          plantation_id: string
          prochaine_intervention?: string | null
          recommandations?: string | null
          statut?: string
          ticket_id?: string | null
          travaux_realises?: string | null
          type_visite?: string
          updated_at?: string
        }
        Update: {
          agent_technique_id?: string | null
          client_id?: string | null
          client_visible?: boolean
          constat?: string | null
          contenu_client?: string | null
          created_at?: string
          created_by?: string | null
          date_visite?: string
          equipe_id?: string | null
          etat_plantation?: string | null
          id?: string
          localisation_gps_lat?: number | null
          localisation_gps_lng?: number | null
          observations?: string | null
          plantation_id?: string
          prochaine_intervention?: string | null
          recommandations?: string | null
          statut?: string
          ticket_id?: string | null
          travaux_realises?: string | null
          type_visite?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_agent_technique_id_fkey"
            columns: ["agent_technique_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rapports_visites_techniques_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "tickets_techniques"
            referencedColumns: ["id"]
          },
        ]
      }
      rate_limits: {
        Row: {
          action: string
          attempts: number
          blocked_until: string | null
          created_at: string | null
          first_attempt_at: string
          id: string
          identifier: string
        }
        ComputedFields: never
        Insert: {
          action?: string
          attempts?: number
          blocked_until?: string | null
          created_at?: string | null
          first_attempt_at?: string
          id?: string
          identifier: string
        }
        Update: {
          action?: string
          attempts?: number
          blocked_until?: string | null
          created_at?: string | null
          first_attempt_at?: string
          id?: string
          identifier?: string
        }
        Relationships: []
      }
      referentiels_systeme: {
        Row: {
          actif: boolean
          categorie: string
          code: string
          created_at: string
          id: string
          libelle: string
          metadata: NonNullable<Json>
          ordre: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actif?: boolean
          categorie: string
          code: string
          created_at?: string
          id?: string
          libelle: string
          metadata?: NonNullable<Json>
          ordre?: number
          updated_at?: string
        }
        Update: {
          actif?: boolean
          categorie?: string
          code?: string
          created_at?: string
          id?: string
          libelle?: string
          metadata?: NonNullable<Json>
          ordre?: number
          updated_at?: string
        }
        Relationships: []
      }
      regions: {
        Row: {
          code: string | null
          created_at: string | null
          district_id: string | null
          est_active: boolean | null
          id: string
          nom: string
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          created_at?: string | null
          district_id?: string | null
          est_active?: boolean | null
          id?: string
          nom: string
        }
        Update: {
          code?: string | null
          created_at?: string | null
          district_id?: string | null
          est_active?: boolean | null
          id?: string
          nom?: string
        }
        Relationships: [
          {
            foreignKeyName: "regions_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "regions_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
        ]
      }
      remboursements: {
        Row: {
          client_id: string | null
          created_at: string | null
          date_traitement: string | null
          id: string
          mode_remboursement: string | null
          montant: number
          motif: string | null
          numero_compte: string | null
          paiement_id: string | null
          statut: string | null
          traite_par: string | null
        }
        ComputedFields: never
        Insert: {
          client_id?: string | null
          created_at?: string | null
          date_traitement?: string | null
          id?: string
          mode_remboursement?: string | null
          montant: number
          motif?: string | null
          numero_compte?: string | null
          paiement_id?: string | null
          statut?: string | null
          traite_par?: string | null
        }
        Update: {
          client_id?: string | null
          created_at?: string | null
          date_traitement?: string | null
          id?: string
          mode_remboursement?: string | null
          montant?: number
          motif?: string | null
          numero_compte?: string | null
          paiement_id?: string | null
          statut?: string | null
          traite_par?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "remboursements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "remboursements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "remboursements_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "remboursements_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
        ]
      }
      retraits_portefeuille: {
        Row: {
          created_at: string | null
          date_demande: string | null
          date_traitement: string | null
          id: string
          mode_paiement: string | null
          montant: number
          numero_compte: string | null
          portefeuille_id: string | null
          statut: string | null
          traite_par: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          date_demande?: string | null
          date_traitement?: string | null
          id?: string
          mode_paiement?: string | null
          montant: number
          numero_compte?: string | null
          portefeuille_id?: string | null
          statut?: string | null
          traite_par?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string | null
          date_demande?: string | null
          date_traitement?: string | null
          id?: string
          mode_paiement?: string | null
          montant?: number
          numero_compte?: string | null
          portefeuille_id?: string | null
          statut?: string | null
          traite_par?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "retraits_portefeuille_portefeuille_id_fkey"
            columns: ["portefeuille_id"]
            isOneToOne: false
            referencedRelation: "portefeuilles"
            referencedColumns: ["id"]
          },
        ]
      }
      role_permissions: {
        Row: {
          created_at: string
          id: string
          permission_code: string
          role_code: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          permission_code: string
          role_code: string
        }
        Update: {
          created_at?: string
          id?: string
          permission_code?: string
          role_code?: string
        }
        Relationships: []
      }
      sous_prefectures: {
        Row: {
          code: string | null
          code_sp: string | null
          created_at: string | null
          departement_id: string | null
          est_active: boolean | null
          id: string
          nom: string
          sp_assigned_at: string | null
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          code_sp?: string | null
          created_at?: string | null
          departement_id?: string | null
          est_active?: boolean | null
          id?: string
          nom: string
          sp_assigned_at?: string | null
        }
        Update: {
          code?: string | null
          code_sp?: string | null
          created_at?: string | null
          departement_id?: string | null
          est_active?: boolean | null
          id?: string
          nom?: string
          sp_assigned_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "sous_prefectures_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sous_prefectures_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
        ]
      }
      strategic_actions: {
        Row: {
          corrective_action: string | null
          created_at: string
          created_by: string
          current_value: number
          department: string
          dependency_notes: string | null
          description: string | null
          due_on: string | null
          id: string
          indicator: string | null
          last_reviewed_at: string | null
          milestone_name: string | null
          owner_profile_id: string | null
          plan_id: string
          priority: string
          progress_percent: number
          project_name: string | null
          risk_description: string | null
          starts_on: string | null
          status: string
          target_value: number | null
          team_id: string | null
          title: string
          unit: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          corrective_action?: string | null
          created_at?: string
          created_by?: string
          current_value?: number
          department: string
          dependency_notes?: string | null
          description?: string | null
          due_on?: string | null
          id?: string
          indicator?: string | null
          last_reviewed_at?: string | null
          milestone_name?: string | null
          owner_profile_id?: string | null
          plan_id: string
          priority?: string
          progress_percent?: number
          project_name?: string | null
          risk_description?: string | null
          starts_on?: string | null
          status?: string
          target_value?: number | null
          team_id?: string | null
          title: string
          unit?: string | null
          updated_at?: string
        }
        Update: {
          corrective_action?: string | null
          created_at?: string
          created_by?: string
          current_value?: number
          department?: string
          dependency_notes?: string | null
          description?: string | null
          due_on?: string | null
          id?: string
          indicator?: string | null
          last_reviewed_at?: string | null
          milestone_name?: string | null
          owner_profile_id?: string | null
          plan_id?: string
          priority?: string
          progress_percent?: number
          project_name?: string | null
          risk_description?: string | null
          starts_on?: string | null
          status?: string
          target_value?: number | null
          team_id?: string | null
          title?: string
          unit?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "strategic_actions_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "strategic_actions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "strategic_plans"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "strategic_actions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
        ]
      }
      strategic_plan_audit: {
        Row: {
          action: string
          actor_id: string | null
          after_data: Json | null
          before_data: Json | null
          created_at: string
          entity_id: string | null
          entity_type: string
          id: number
          plan_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          after_data?: Json | null
          before_data?: Json | null
          created_at?: string
          entity_id?: string | null
          entity_type: string
          id?: never
          plan_id?: string | null
        }
        Update: {
          action?: string
          actor_id?: string | null
          after_data?: Json | null
          before_data?: Json | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string
          id?: never
          plan_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "strategic_plan_audit_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "strategic_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      strategic_plans: {
        Row: {
          approved_at: string | null
          approved_by: string | null
          assumptions: string | null
          closed_at: string | null
          created_at: string
          created_by: string
          currency_code: string
          fiscal_year: number
          id: string
          period_end: string | null
          period_start: string | null
          planning_horizon: string
          review_notes: string | null
          scenario_name: string
          status: string
          strategic_objective: string | null
          submitted_at: string | null
          title: string
          updated_at: string
          version_number: number
        }
        ComputedFields: never
        Insert: {
          approved_at?: string | null
          approved_by?: string | null
          assumptions?: string | null
          closed_at?: string | null
          created_at?: string
          created_by?: string
          currency_code?: string
          fiscal_year: number
          id?: string
          period_end?: string | null
          period_start?: string | null
          planning_horizon?: string
          review_notes?: string | null
          scenario_name?: string
          status?: string
          strategic_objective?: string | null
          submitted_at?: string | null
          title: string
          updated_at?: string
          version_number?: number
        }
        Update: {
          approved_at?: string | null
          approved_by?: string | null
          assumptions?: string | null
          closed_at?: string | null
          created_at?: string
          created_by?: string
          currency_code?: string
          fiscal_year?: number
          id?: string
          period_end?: string | null
          period_start?: string | null
          planning_horizon?: string
          review_notes?: string | null
          scenario_name?: string
          status?: string
          strategic_objective?: string | null
          submitted_at?: string | null
          title?: string
          updated_at?: string
          version_number?: number
        }
        Relationships: []
      }
      tickets_techniques: {
        Row: {
          assigne_a: string | null
          assigne_le: string | null
          categorie: string | null
          client_id: string | null
          created_at: string | null
          cree_par: string | null
          date_resolution: string | null
          description: string | null
          equipe_id: string | null
          id: string
          plantation_id: string | null
          priorite: string | null
          pris_en_charge_at: string | null
          region_id: string | null
          resolution_note: string | null
          statut: string | null
          titre: string
          traite_at: string | null
          traite_par: string | null
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          assigne_a?: string | null
          assigne_le?: string | null
          categorie?: string | null
          client_id?: string | null
          created_at?: string | null
          cree_par?: string | null
          date_resolution?: string | null
          description?: string | null
          equipe_id?: string | null
          id?: string
          plantation_id?: string | null
          priorite?: string | null
          pris_en_charge_at?: string | null
          region_id?: string | null
          resolution_note?: string | null
          statut?: string | null
          titre: string
          traite_at?: string | null
          traite_par?: string | null
          updated_at?: string | null
        }
        Update: {
          assigne_a?: string | null
          assigne_le?: string | null
          categorie?: string | null
          client_id?: string | null
          created_at?: string | null
          cree_par?: string | null
          date_resolution?: string | null
          description?: string | null
          equipe_id?: string | null
          id?: string
          plantation_id?: string | null
          priorite?: string | null
          pris_en_charge_at?: string | null
          region_id?: string | null
          resolution_note?: string | null
          statut?: string | null
          titre?: string
          traite_at?: string | null
          traite_par?: string | null
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_assigne_a_fkey"
            columns: ["assigne_a"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "tickets_techniques_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_cree_par_fkey"
            columns: ["cree_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_plantation_id_fkey"
            columns: ["plantation_id"]
            isOneToOne: false
            referencedRelation: "plantations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "tickets_techniques_traite_par_fkey"
            columns: ["traite_par"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      transferts_paiements: {
        Row: {
          client_dest_id: string | null
          client_source_id: string | null
          created_at: string | null
          effectue_par: string | null
          id: string
          montant: number
          motif: string | null
          statut: string | null
        }
        ComputedFields: never
        Insert: {
          client_dest_id?: string | null
          client_source_id?: string | null
          created_at?: string | null
          effectue_par?: string | null
          id?: string
          montant: number
          motif?: string | null
          statut?: string | null
        }
        Update: {
          client_dest_id?: string | null
          client_source_id?: string | null
          created_at?: string | null
          effectue_par?: string | null
          id?: string
          montant?: number
          motif?: string | null
          statut?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "transferts_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "transferts_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_dest_id_fkey"
            columns: ["client_dest_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_paiements_client_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "transferts_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "transferts_source_id_fkey"
            columns: ["client_source_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
        ]
      }
      user_permission_overrides: {
        Row: {
          created_at: string
          effect: string
          granted_by: string
          id: string
          permission_code: string
          reason: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          effect: string
          granted_by?: string
          id?: string
          permission_code: string
          reason?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          effect?: string
          granted_by?: string
          id?: string
          permission_code?: string
          reason?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_permission_overrides_permission_code_fkey"
            columns: ["permission_code"]
            isOneToOne: false
            referencedRelation: "app_permissions"
            referencedColumns: ["code"]
          },
        ]
      }
      user_roles: {
        Row: {
          created_at: string | null
          id: string
          is_primary: boolean
          role: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          id?: string
          is_primary?: boolean
          role: string
          user_id: string
        }
        Update: {
          created_at?: string | null
          id?: string
          is_primary?: boolean
          role?: string
          user_id?: string
        }
        Relationships: []
      }
      villages: {
        Row: {
          annee: number
          code: string | null
          created_at: string | null
          est_actif: boolean | null
          id: string
          nom: string
          population: number | null
          source: string
          sous_prefecture_id: string | null
          type_localite: string
        }
        ComputedFields: never
        Insert: {
          annee?: number
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom: string
          population?: number | null
          source?: string
          sous_prefecture_id?: string | null
          type_localite?: string
        }
        Update: {
          annee?: number
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          id?: string
          nom?: string
          population?: number | null
          source?: string
          sous_prefecture_id?: string | null
          type_localite?: string
        }
        Relationships: [
          {
            foreignKeyName: "villages_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "villages_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_availability: {
        Row: {
          availability_type: string
          created_at: string
          ends_at: string
          id: string
          note: string | null
          profile_id: string
          starts_at: string
          updated_at: string
          visibility: string
        }
        ComputedFields: never
        Insert: {
          availability_type: string
          created_at?: string
          ends_at: string
          id?: string
          note?: string | null
          profile_id: string
          starts_at: string
          updated_at?: string
          visibility?: string
        }
        Update: {
          availability_type?: string
          created_at?: string
          ends_at?: string
          id?: string
          note?: string | null
          profile_id?: string
          starts_at?: string
          updated_at?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_availability_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_decision_audit: {
        Row: {
          action: string
          actor_profile_id: string | null
          created_at: string
          entity_id: string | null
          entity_type: string
          id: number
          metadata: NonNullable<Json>
          summary: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_profile_id?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type: string
          id?: never
          metadata?: NonNullable<Json>
          summary: string
        }
        Update: {
          action?: string
          actor_profile_id?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string
          id?: never
          metadata?: NonNullable<Json>
          summary?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_decision_audit_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_document_comments: {
        Row: {
          author_profile_id: string
          body: string
          created_at: string
          document_id: string
          id: string
        }
        ComputedFields: never
        Insert: {
          author_profile_id: string
          body: string
          created_at?: string
          document_id: string
          id?: string
        }
        Update: {
          author_profile_id?: string
          body?: string
          created_at?: string
          document_id?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_comments_author_profile_id_fkey"
            columns: ["author_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_comments_document_id_fkey"
            columns: ["document_id"]
            isOneToOne: false
            referencedRelation: "workspace_documents"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_document_members: {
        Row: {
          created_at: string
          created_by_profile_id: string
          document_id: string
          id: string
          permission: string
          profile_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_profile_id: string
          document_id: string
          id?: string
          permission?: string
          profile_id: string
        }
        Update: {
          created_at?: string
          created_by_profile_id?: string
          document_id?: string
          id?: string
          permission?: string
          profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_document_id_fkey"
            columns: ["document_id"]
            isOneToOne: false
            referencedRelation: "workspace_documents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_document_versions: {
        Row: {
          changed_by_profile_id: string | null
          content_text: string
          created_at: string
          document_id: string
          document_type: string
          id: string
          title: string
        }
        ComputedFields: never
        Insert: {
          changed_by_profile_id?: string | null
          content_text: string
          created_at?: string
          document_id: string
          document_type: string
          id?: string
          title: string
        }
        Update: {
          changed_by_profile_id?: string | null
          content_text?: string
          created_at?: string
          document_id?: string
          document_type?: string
          id?: string
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_document_versions_changed_by_profile_id_fkey"
            columns: ["changed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_document_versions_document_id_fkey"
            columns: ["document_id"]
            isOneToOne: false
            referencedRelation: "workspace_documents"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_documents: {
        Row: {
          content_text: string
          created_at: string
          document_type: string
          file_name: string | null
          folder_path: string
          id: string
          mime_type: string | null
          owner_profile_id: string
          storage_path: string | null
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          content_text?: string
          created_at?: string
          document_type?: string
          file_name?: string | null
          folder_path?: string
          id?: string
          mime_type?: string | null
          owner_profile_id: string
          storage_path?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          content_text?: string
          created_at?: string
          document_type?: string
          file_name?: string | null
          folder_path?: string
          id?: string
          mime_type?: string | null
          owner_profile_id?: string
          storage_path?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_documents_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_event_external_guests: {
        Row: {
          created_at: string
          email: string
          email_provider: string | null
          email_status: string
          event_id: string
          full_name: string | null
          id: string
          invited_by_profile_id: string
          last_error: string | null
          provider_message_id: string | null
          sent_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          email_provider?: string | null
          email_status?: string
          event_id: string
          full_name?: string | null
          id?: string
          invited_by_profile_id: string
          last_error?: string | null
          provider_message_id?: string | null
          sent_at?: string | null
        }
        Update: {
          created_at?: string
          email?: string
          email_provider?: string | null
          email_status?: string
          event_id?: string
          full_name?: string | null
          id?: string
          invited_by_profile_id?: string
          last_error?: string | null
          provider_message_id?: string | null
          sent_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "workspace_event_external_guests_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "workspace_events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_event_external_guests_invited_by_profile_id_fkey"
            columns: ["invited_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_event_participants: {
        Row: {
          created_at: string
          event_id: string
          profile_id: string
          response: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_id: string
          profile_id: string
          response?: string
        }
        Update: {
          created_at?: string
          event_id?: string
          profile_id?: string
          response?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_event_participants_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "workspace_events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_event_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_events: {
        Row: {
          alarm_enabled: boolean
          all_day: boolean
          created_at: string
          created_by_profile_id: string
          description: string | null
          ends_at: string
          event_type: string
          id: string
          linked_meeting_id: string | null
          location: string | null
          recurrence_rule: string
          reminder_offset_minutes: number | null
          starts_at: string
          status: string
          timezone: string
          title: string
          updated_at: string
          visibility: string
        }
        ComputedFields: never
        Insert: {
          alarm_enabled?: boolean
          all_day?: boolean
          created_at?: string
          created_by_profile_id: string
          description?: string | null
          ends_at: string
          event_type?: string
          id?: string
          linked_meeting_id?: string | null
          location?: string | null
          recurrence_rule?: string
          reminder_offset_minutes?: number | null
          starts_at: string
          status?: string
          timezone?: string
          title: string
          updated_at?: string
          visibility?: string
        }
        Update: {
          alarm_enabled?: boolean
          all_day?: boolean
          created_at?: string
          created_by_profile_id?: string
          description?: string | null
          ends_at?: string
          event_type?: string
          id?: string
          linked_meeting_id?: string | null
          location?: string | null
          recurrence_rule?: string
          reminder_offset_minutes?: number | null
          starts_at?: string
          status?: string
          timezone?: string
          title?: string
          updated_at?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_events_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_events_linked_meeting_id_fkey"
            columns: ["linked_meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_job_assignments: {
        Row: {
          acknowledged_at: string | null
          acknowledgement: string
          assigned_by_profile_id: string
          created_at: string
          effective_from: string
          effective_to: string | null
          id: string
          job_description_id: string
          notes: string | null
          profile_id: string
        }
        ComputedFields: never
        Insert: {
          acknowledged_at?: string | null
          acknowledgement?: string
          assigned_by_profile_id: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          job_description_id: string
          notes?: string | null
          profile_id: string
        }
        Update: {
          acknowledged_at?: string | null
          acknowledgement?: string
          assigned_by_profile_id?: string
          created_at?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          job_description_id?: string
          notes?: string | null
          profile_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_job_description_id_fkey"
            columns: ["job_description_id"]
            isOneToOne: false
            referencedRelation: "workspace_job_descriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_assignments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_job_descriptions: {
        Row: {
          access_profile: string
          created_at: string
          created_by_profile_id: string
          department: string | null
          id: string
          objectives: NonNullable<Json>
          published_at: string | null
          purpose: string
          reports_to_role: string | null
          required_skills: NonNullable<Json>
          responsibilities: NonNullable<Json>
          role_code: string | null
          status: string
          title: string
          updated_at: string
          updated_by_profile_id: string | null
          version: number
        }
        ComputedFields: never
        Insert: {
          access_profile?: string
          created_at?: string
          created_by_profile_id: string
          department?: string | null
          id?: string
          objectives?: NonNullable<Json>
          published_at?: string | null
          purpose: string
          reports_to_role?: string | null
          required_skills?: NonNullable<Json>
          responsibilities?: NonNullable<Json>
          role_code?: string | null
          status?: string
          title: string
          updated_at?: string
          updated_by_profile_id?: string | null
          version?: number
        }
        Update: {
          access_profile?: string
          created_at?: string
          created_by_profile_id?: string
          department?: string | null
          id?: string
          objectives?: NonNullable<Json>
          published_at?: string | null
          purpose?: string
          reports_to_role?: string | null
          required_skills?: NonNullable<Json>
          responsibilities?: NonNullable<Json>
          role_code?: string | null
          status?: string
          title?: string
          updated_at?: string
          updated_by_profile_id?: string | null
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_reports_to_role_fkey"
            columns: ["reports_to_role"]
            isOneToOne: false
            referencedRelation: "app_roles"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_reports_to_role_fkey"
            columns: ["reports_to_role"]
            isOneToOne: false
            referencedRelation: "v_public_signup_roles"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_role_code_fkey"
            columns: ["role_code"]
            isOneToOne: true
            referencedRelation: "app_roles"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_role_code_fkey"
            columns: ["role_code"]
            isOneToOne: true
            referencedRelation: "v_public_signup_roles"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_job_descriptions_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_leave_requests: {
        Row: {
          created_at: string
          ends_on: string
          id: string
          leave_type: string
          profile_id: string
          reason: string | null
          review_comment: string | null
          reviewed_at: string | null
          reviewed_by_profile_id: string | null
          starts_on: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          ends_on: string
          id?: string
          leave_type: string
          profile_id: string
          reason?: string | null
          review_comment?: string | null
          reviewed_at?: string | null
          reviewed_by_profile_id?: string | null
          starts_on: string
          status?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          ends_on?: string
          id?: string
          leave_type?: string
          profile_id?: string
          reason?: string | null
          review_comment?: string | null
          reviewed_at?: string | null
          reviewed_by_profile_id?: string | null
          starts_on?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_leave_requests_reviewed_by_profile_id_fkey"
            columns: ["reviewed_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_notifications: {
        Row: {
          actor_profile_id: string | null
          body: string | null
          created_at: string
          entity_id: string | null
          entity_type: string | null
          id: string
          notification_type: string
          push_sent_at: string | null
          read_at: string | null
          recipient_profile_id: string
          target_path: string | null
          title: string
        }
        ComputedFields: never
        Insert: {
          actor_profile_id?: string | null
          body?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          notification_type: string
          push_sent_at?: string | null
          read_at?: string | null
          recipient_profile_id: string
          target_path?: string | null
          title: string
        }
        Update: {
          actor_profile_id?: string | null
          body?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          notification_type?: string
          push_sent_at?: string | null
          read_at?: string | null
          recipient_profile_id?: string
          target_path?: string | null
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_actor_profile_id_fkey"
            columns: ["actor_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_notifications_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_objectives: {
        Row: {
          created_at: string
          created_by_profile_id: string
          current_value: number | null
          description: string | null
          due_on: string | null
          id: string
          metric: string | null
          profile_id: string
          starts_on: string | null
          status: string
          target_value: number | null
          title: string
          unit: string | null
          updated_at: string
          updated_by_profile_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_profile_id: string
          current_value?: number | null
          description?: string | null
          due_on?: string | null
          id?: string
          metric?: string | null
          profile_id: string
          starts_on?: string | null
          status?: string
          target_value?: number | null
          title: string
          unit?: string | null
          updated_at?: string
          updated_by_profile_id?: string | null
        }
        Update: {
          created_at?: string
          created_by_profile_id?: string
          current_value?: number | null
          description?: string | null
          due_on?: string | null
          id?: string
          metric?: string | null
          profile_id?: string
          starts_on?: string | null
          status?: string
          target_value?: number | null
          title?: string
          unit?: string | null
          updated_at?: string
          updated_by_profile_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_objectives_updated_by_profile_id_fkey"
            columns: ["updated_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_performance_reviews: {
        Row: {
          acknowledged_at: string | null
          created_at: string
          id: string
          improvements: string | null
          next_steps: string | null
          period_end: string
          period_start: string
          profile_id: string
          rating: number | null
          reviewer_profile_id: string
          status: string
          strengths: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          acknowledged_at?: string | null
          created_at?: string
          id?: string
          improvements?: string | null
          next_steps?: string | null
          period_end: string
          period_start: string
          profile_id: string
          rating?: number | null
          reviewer_profile_id: string
          status?: string
          strengths?: string | null
          updated_at?: string
        }
        Update: {
          acknowledged_at?: string | null
          created_at?: string
          id?: string
          improvements?: string | null
          next_steps?: string | null
          period_end?: string
          period_start?: string
          profile_id?: string
          rating?: number | null
          reviewer_profile_id?: string
          status?: string
          strengths?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_performance_reviews_reviewer_profile_id_fkey"
            columns: ["reviewer_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_project_members: {
        Row: {
          created_at: string
          member_role: string
          profile_id: string
          project_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          member_role?: string
          profile_id: string
          project_id: string
        }
        Update: {
          created_at?: string
          member_role?: string
          profile_id?: string
          project_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_project_members_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_project_members_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "workspace_projects"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_projects: {
        Row: {
          created_at: string
          description: string | null
          due_on: string | null
          id: string
          name: string
          owner_profile_id: string
          starts_on: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          due_on?: string | null
          id?: string
          name: string
          owner_profile_id: string
          starts_on?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          due_on?: string | null
          id?: string
          name?: string
          owner_profile_id?: string
          starts_on?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_projects_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      workspace_reminders: {
        Row: {
          attempts: number
          channel: string
          created_at: string
          created_by_profile_id: string | null
          event_id: string | null
          id: string
          last_error: string | null
          meeting_id: string | null
          recipient_profile_id: string
          remind_at: string
          reminder_offset_minutes: number | null
          sent_at: string | null
          status: string
          task_id: string | null
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          channel?: string
          created_at?: string
          created_by_profile_id?: string | null
          event_id?: string | null
          id?: string
          last_error?: string | null
          meeting_id?: string | null
          recipient_profile_id: string
          remind_at: string
          reminder_offset_minutes?: number | null
          sent_at?: string | null
          status?: string
          task_id?: string | null
        }
        Update: {
          attempts?: number
          channel?: string
          created_at?: string
          created_by_profile_id?: string | null
          event_id?: string | null
          id?: string
          last_error?: string | null
          meeting_id?: string | null
          recipient_profile_id?: string
          remind_at?: string
          reminder_offset_minutes?: number | null
          sent_at?: string | null
          status?: string
          task_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "workspace_events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_meeting_id_fkey"
            columns: ["meeting_id"]
            isOneToOne: false
            referencedRelation: "internal_meetings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reminders_task_id_fkey"
            columns: ["task_id"]
            isOneToOne: false
            referencedRelation: "workspace_tasks"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_reporting_lines: {
        Row: {
          assigned_by_profile_id: string
          created_at: string
          department: string | null
          id: string
          manager_profile_id: string | null
          profile_id: string
          team_id: string | null
          valid_from: string
          valid_to: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_by_profile_id: string
          created_at?: string
          department?: string | null
          id?: string
          manager_profile_id?: string | null
          profile_id: string
          team_id?: string | null
          valid_from?: string
          valid_to?: string | null
        }
        Update: {
          assigned_by_profile_id?: string
          created_at?: string
          department?: string | null
          id?: string
          manager_profile_id?: string | null
          profile_id?: string
          team_id?: string | null
          valid_from?: string
          valid_to?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_assigned_by_profile_id_fkey"
            columns: ["assigned_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_manager_profile_id_fkey"
            columns: ["manager_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_reporting_lines_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_task_participants: {
        Row: {
          created_at: string
          profile_id: string
          task_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          profile_id: string
          task_id: string
        }
        Update: {
          created_at?: string
          profile_id?: string
          task_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_task_participants_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_task_participants_task_id_fkey"
            columns: ["task_id"]
            isOneToOne: false
            referencedRelation: "workspace_tasks"
            referencedColumns: ["id"]
          },
        ]
      }
      workspace_tasks: {
        Row: {
          assigned_to_profile_id: string | null
          completed_at: string | null
          created_at: string
          created_by_profile_id: string
          description: string | null
          due_at: string | null
          id: string
          linked_client_id: string | null
          linked_event_id: string | null
          priority: string
          status: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_to_profile_id?: string | null
          completed_at?: string | null
          created_at?: string
          created_by_profile_id: string
          description?: string | null
          due_at?: string | null
          id?: string
          linked_client_id?: string | null
          linked_event_id?: string | null
          priority?: string
          status?: string
          title: string
          updated_at?: string
        }
        Update: {
          assigned_to_profile_id?: string | null
          completed_at?: string | null
          created_at?: string
          created_by_profile_id?: string
          description?: string | null
          due_at?: string | null
          id?: string
          linked_client_id?: string | null
          linked_event_id?: string | null
          priority?: string
          status?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_assigned_to_profile_id_fkey"
            columns: ["assigned_to_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_created_by_profile_id_fkey"
            columns: ["created_by_profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "workspace_tasks_linked_client_id_fkey"
            columns: ["linked_client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "workspace_tasks_linked_client_id_fkey"
            columns: ["linked_client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "workspace_tasks_linked_client_id_fkey"
            columns: ["linked_client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "workspace_tasks_linked_event_id_fkey"
            columns: ["linked_event_id"]
            isOneToOne: false
            referencedRelation: "workspace_events"
            referencedColumns: ["id"]
          },
        ]
      }
      zone_assignments: {
        Row: {
          created_at: string | null
          created_by: string | null
          id: string
          user_id: string
          zone_id: string
          zone_type: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          created_by?: string | null
          id?: string
          user_id: string
          zone_id: string
          zone_type: string
        }
        Update: {
          created_at?: string | null
          created_by?: string | null
          id?: string
          user_id?: string
          zone_id?: string
          zone_type?: string
        }
        Relationships: []
      }
    }
    Views: {
      crm_duplicate_contact_candidates: {
        Row: {
          duplicate_id: string | null
          duplicate_name: string | null
          duplicate_reason: string | null
          duplicate_table: string | null
          first_contact_name: string | null
          first_id: string | null
          first_table: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      crm_party_duplicate_review: {
        Row: {
          email_a: string | null
          email_b: string | null
          motif: string | null
          nom_a: string | null
          nom_b: string | null
          party_id_a: string | null
          party_id_b: string | null
          telephone_a: string | null
          telephone_b: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      profils_annuaire: {
        Row: {
          actif: boolean | null
          created_at: string | null
          departement: string | null
          district_id: string | null
          email: string | null
          equipe_id: string | null
          id: string | null
          nom_complet: string | null
          photo_url: string | null
          poste: string | null
          region_id: string | null
          telephone: string | null
          user_id: string | null
          username: string | null
          whatsapp: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_client_synthese: {
        Row: {
          client_id: string | null
          compte_actif: boolean | null
          contrat_debut_at: string | null
          contrat_fin_at: string | null
          duree_paiement_mois: number | null
          gestion_type: string | null
          id_unique: string | null
          jours_retard: number | null
          mois_payes: number | null
          mois_restants: number | null
          montant_total_contrat: number | null
          nom_complet: string | null
          offre_id: string | null
          offre_nom: string | null
          phase_actuelle: string | null
          pourcentage_avancement: number | null
          pourcentage_revenus_reverses: number | null
          prochaine_echeance: string | null
          reste_a_payer: number | null
          taux_journalier_ha: number | null
          total_hectares: number | null
          total_paye: number | null
          tranche_superficie: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "clients_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "offres"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_offre_id_fkey"
            columns: ["offre_id"]
            isOneToOne: false
            referencedRelation: "v_public_offre_prix"
            referencedColumns: ["id"]
          },
        ]
      }
      v_clients_par_superficie: {
        Row: {
          libelle: string | null
          nombre_clients: number | null
          ordre: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_cycle_installation_dashboard: {
        Row: {
          clients_concernes: number | null
          clients_realises: number | null
          type_intervention: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_geo_campements: {
        Row: {
          annee: number | null
          code: string | null
          created_at: string | null
          departement_nom: string | null
          district_nom: string | null
          est_actif: boolean | null
          est_effectivement_actif: boolean | null
          id: string | null
          latitude: number | null
          longitude: number | null
          nom: string | null
          population: number | null
          region_nom: string | null
          source: string | null
          sous_prefecture_id: string | null
          sous_prefecture_nom: string | null
          type: string | null
          village_noyau_id: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "campements_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_village_noyau_id_fkey"
            columns: ["village_noyau_id"]
            isOneToOne: false
            referencedRelation: "v_geo_villages"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campements_village_noyau_id_fkey"
            columns: ["village_noyau_id"]
            isOneToOne: false
            referencedRelation: "villages"
            referencedColumns: ["id"]
          },
        ]
      }
      v_geo_departements: {
        Row: {
          code: string | null
          created_at: string | null
          district_actif: boolean | null
          est_actif: boolean | null
          est_actif_effectif: boolean | null
          id: string | null
          nom: string | null
          region_actif: boolean | null
          region_id: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "departements_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "departements_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
        ]
      }
      v_geo_districts: {
        Row: {
          code: string | null
          created_at: string | null
          est_actif: boolean | null
          est_actif_effectif: boolean | null
          id: string | null
          nom: string | null
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          est_actif_effectif?: boolean | null
          id?: string | null
          nom?: string | null
        }
        Update: {
          code?: string | null
          created_at?: string | null
          est_actif?: boolean | null
          est_actif_effectif?: boolean | null
          id?: string | null
          nom?: string | null
        }
        Relationships: []
      }
      v_geo_regions: {
        Row: {
          code: string | null
          created_at: string | null
          district_actif: boolean | null
          district_id: string | null
          est_active: boolean | null
          est_active_effectif: boolean | null
          id: string | null
          nom: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "regions_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "regions_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
        ]
      }
      v_geo_sous_prefectures: {
        Row: {
          code: string | null
          code_sp: string | null
          created_at: string | null
          departement_actif: boolean | null
          departement_id: string | null
          departement_nom: string | null
          district_actif: boolean | null
          district_nom: string | null
          est_active: boolean | null
          est_active_effectif: boolean | null
          id: string | null
          nom: string | null
          region_actif: boolean | null
          region_nom: string | null
          sp_assigned_at: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "sous_prefectures_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "departements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sous_prefectures_departement_id_fkey"
            columns: ["departement_id"]
            isOneToOne: false
            referencedRelation: "v_geo_departements"
            referencedColumns: ["id"]
          },
        ]
      }
      v_geo_villages: {
        Row: {
          code: string | null
          created_at: string | null
          departement_actif: boolean | null
          district_actif: boolean | null
          est_actif: boolean | null
          est_actif_effectif: boolean | null
          id: string | null
          nom: string | null
          region_actif: boolean | null
          sous_prefecture_active: boolean | null
          sous_prefecture_id: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "villages_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "sous_prefectures"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "villages_sous_prefecture_id_fkey"
            columns: ["sous_prefecture_id"]
            isOneToOne: false
            referencedRelation: "v_geo_sous_prefectures"
            referencedColumns: ["id"]
          },
        ]
      }
      v_internal_users: {
        Row: {
          actif: boolean | null
          adresse_mail_secondaire: string | null
          contact_urgence_email: string | null
          contact_urgence_nom: string | null
          contact_urgence_photo_url: string | null
          contact_urgence_prenom: string | null
          contact_urgence_telephone1: string | null
          contact_urgence_telephone1_indicatif: string | null
          contact_urgence_telephone1_local: string | null
          contact_urgence_telephone2: string | null
          contact_urgence_telephone2_indicatif: string | null
          contact_urgence_telephone2_local: string | null
          created_at: string | null
          departement: string | null
          district_id: string | null
          email: string | null
          equipe_id: string | null
          genre: string | null
          id: string | null
          nom: string | null
          nom_complet: string | null
          numero_piece_identite: string | null
          password_change_required: boolean | null
          photo_url: string | null
          piece_identite_page_principale_url: string | null
          piece_identite_recto_url: string | null
          piece_identite_url: string | null
          piece_identite_verso_url: string | null
          poste: string | null
          prenoms: string | null
          quartier: string | null
          region_id: string | null
          relation_rh: string | null
          salaire_base: number | null
          taux_commission: number | null
          telephone: string | null
          telephone_indicatif: string | null
          telephone_local: string | null
          telephone_principal_whatsapp: boolean | null
          telephone_secondaire: string | null
          telephone_secondaire_indicatif: string | null
          telephone_secondaire_local: string | null
          telephone_secondaire_whatsapp: boolean | null
          telephone_whatsapp: boolean | null
          type_compte: string | null
          type_piece_identite: string | null
          updated_at: string | null
          user_id: string | null
          username: string | null
          ville: string | null
          whatsapp: string | null
          whatsapp_indicatif: string | null
          whatsapp_local: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          adresse_mail_secondaire?: string | null
          contact_urgence_email?: string | null
          contact_urgence_nom?: string | null
          contact_urgence_photo_url?: string | null
          contact_urgence_prenom?: string | null
          contact_urgence_telephone1?: string | null
          contact_urgence_telephone1_indicatif?: string | null
          contact_urgence_telephone1_local?: string | null
          contact_urgence_telephone2?: string | null
          contact_urgence_telephone2_indicatif?: string | null
          contact_urgence_telephone2_local?: string | null
          created_at?: string | null
          departement?: string | null
          district_id?: string | null
          email?: string | null
          equipe_id?: string | null
          genre?: string | null
          id?: string | null
          nom?: string | null
          nom_complet?: string | null
          numero_piece_identite?: string | null
          password_change_required?: boolean | null
          photo_url?: string | null
          piece_identite_page_principale_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_url?: string | null
          piece_identite_verso_url?: string | null
          poste?: string | null
          prenoms?: string | null
          quartier?: string | null
          region_id?: string | null
          relation_rh?: string | null
          salaire_base?: number | null
          taux_commission?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_principal_whatsapp?: boolean | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          telephone_secondaire_whatsapp?: boolean | null
          telephone_whatsapp?: boolean | null
          type_compte?: string | null
          type_piece_identite?: string | null
          updated_at?: string | null
          user_id?: string | null
          username?: string | null
          ville?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Update: {
          actif?: boolean | null
          adresse_mail_secondaire?: string | null
          contact_urgence_email?: string | null
          contact_urgence_nom?: string | null
          contact_urgence_photo_url?: string | null
          contact_urgence_prenom?: string | null
          contact_urgence_telephone1?: string | null
          contact_urgence_telephone1_indicatif?: string | null
          contact_urgence_telephone1_local?: string | null
          contact_urgence_telephone2?: string | null
          contact_urgence_telephone2_indicatif?: string | null
          contact_urgence_telephone2_local?: string | null
          created_at?: string | null
          departement?: string | null
          district_id?: string | null
          email?: string | null
          equipe_id?: string | null
          genre?: string | null
          id?: string | null
          nom?: string | null
          nom_complet?: string | null
          numero_piece_identite?: string | null
          password_change_required?: boolean | null
          photo_url?: string | null
          piece_identite_page_principale_url?: string | null
          piece_identite_recto_url?: string | null
          piece_identite_url?: string | null
          piece_identite_verso_url?: string | null
          poste?: string | null
          prenoms?: string | null
          quartier?: string | null
          region_id?: string | null
          relation_rh?: string | null
          salaire_base?: number | null
          taux_commission?: number | null
          telephone?: string | null
          telephone_indicatif?: string | null
          telephone_local?: string | null
          telephone_principal_whatsapp?: boolean | null
          telephone_secondaire?: string | null
          telephone_secondaire_indicatif?: string | null
          telephone_secondaire_local?: string | null
          telephone_secondaire_whatsapp?: boolean | null
          telephone_whatsapp?: boolean | null
          type_compte?: string | null
          type_piece_identite?: string | null
          updated_at?: string | null
          user_id?: string | null
          username?: string | null
          ville?: string | null
          whatsapp?: string | null
          whatsapp_indicatif?: string | null
          whatsapp_local?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "profiles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_district_id_fkey"
            columns: ["district_id"]
            isOneToOne: false
            referencedRelation: "v_geo_districts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_equipe_id_fkey"
            columns: ["equipe_id"]
            isOneToOne: false
            referencedRelation: "v_performance_equipes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
        ]
      }
      v_monnaie_clients: {
        Row: {
          client_id: string | null
          monnaie_client: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_performance_equipes: {
        Row: {
          clients: number | null
          hectares: number | null
          id: string | null
          interventions: number | null
          nom: string | null
          region_id: string | null
          type_equipe: string | null
        }
        ComputedFields: never
        Insert: {
          clients?: never
          hectares?: never
          id?: string | null
          interventions?: never
          nom?: string | null
          region_id?: string | null
          type_equipe?: string | null
        }
        Update: {
          clients?: never
          hectares?: never
          id?: string | null
          interventions?: never
          nom?: string | null
          region_id?: string | null
          type_equipe?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "equipes_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "regions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "equipes_region_id_fkey"
            columns: ["region_id"]
            isOneToOne: false
            referencedRelation: "v_geo_regions"
            referencedColumns: ["id"]
          },
        ]
      }
      v_planning_budget_control: {
        Row: {
          activity_name: string | null
          actual_amount: number | null
          actual_revenue: number | null
          budget_id: string | null
          budget_initial: number | null
          budget_revised: number | null
          budget_status: string | null
          category: string | null
          committed_amount: number | null
          department: string | null
          execution_percent: number | null
          fiscal_year: number | null
          forecast_amount: number | null
          last_reviewed_at: string | null
          overspend_amount: number | null
          plan_id: string | null
          plan_status: string | null
          plan_title: string | null
          project_name: string | null
          remaining_budget: number | null
          revenue_forecast: number | null
          revenue_variance: number | null
          risk_level: string | null
          team_id: string | null
          uncommitted_budget: number | null
          variance_reason: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "department_budgets_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "strategic_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      v_planning_budget_reconciliation: {
        Row: {
          activity_name: string | null
          budget_id: string | null
          category: string | null
          department: string | null
          linked_actual_expenses: number | null
          linked_actual_revenue: number | null
          linked_expense_transactions: number | null
          linked_revenue_transactions: number | null
          linked_transactions: number | null
          manually_entered_actual_amount: number | null
          manually_entered_actual_revenue: number | null
          period_end: string | null
          period_start: string | null
          plan_id: string | null
          project_name: string | null
          total_allocated: number | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "department_budgets_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "strategic_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      v_portefeuille_commissions: {
        Row: {
          client_id: string | null
          commission_id: string | null
          date_calcul: string | null
          montant_base: number | null
          montant_commission: number | null
          paiement_id: string | null
          periode: string | null
          profile_id: string | null
          statut: string | null
          taux_commission: number | null
          type_commission: string | null
          user_id: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_client_synthese"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "commissions_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "v_monnaie_clients"
            referencedColumns: ["client_id"]
          },
          {
            foreignKeyName: "commissions_paiement_id_fkey"
            columns: ["paiement_id"]
            isOneToOne: false
            referencedRelation: "paiements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_internal_users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart"
            referencedColumns: ["profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["manager_profile_id"]
          },
          {
            foreignKeyName: "commissions_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "v_workspace_organization_chart_with_contacts"
            referencedColumns: ["profile_id"]
          },
        ]
      }
      v_prix_effectif_offres: {
        Row: {
          code: string | null
          nom: string | null
          offre_id: string | null
          pi_base: number | null
          pi_effectif: number | null
          total_base: number | null
          total_effectif: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_public_offre_prix: {
        Row: {
          code: string | null
          duree_paiement_mois: number | null
          famille_offre: string | null
          formules_prix: Json | null
          id: string | null
          mensualite_par_ha: number | null
          montant_cash_par_ha: number | null
          montant_pi_par_ha: number | null
          montant_total_par_ha: number | null
          nom: string | null
        }
        ComputedFields: never
        Insert: {
          code?: string | null
          duree_paiement_mois?: number | null
          famille_offre?: string | null
          formules_prix?: never
          id?: string | null
          mensualite_par_ha?: number | null
          montant_cash_par_ha?: number | null
          montant_pi_par_ha?: number | null
          montant_total_par_ha?: number | null
          nom?: string | null
        }
        Update: {
          code?: string | null
          duree_paiement_mois?: number | null
          famille_offre?: string | null
          formules_prix?: never
          id?: string | null
          mensualite_par_ha?: number | null
          montant_cash_par_ha?: number | null
          montant_pi_par_ha?: number | null
          montant_total_par_ha?: number | null
          nom?: string | null
        }
        Relationships: []
      }
      v_public_remuneration: {
        Row: {
          actif: boolean | null
          annee_application: number | null
          code_regle: string | null
          description: string | null
          montant: number | null
          offre_code: string | null
          role_cible: string | null
          taux_pourcentage: number | null
          type_remuneration: string | null
          updated_at: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_public_signup_roles: {
        Row: {
          actif: boolean | null
          code: string | null
          niveau: number | null
          niveau_couverture: string | null
          nom: string | null
        }
        ComputedFields: never
        Insert: {
          actif?: boolean | null
          code?: string | null
          niveau?: number | null
          niveau_couverture?: string | null
          nom?: never
        }
        Update: {
          actif?: boolean | null
          code?: string | null
          niveau?: number | null
          niveau_couverture?: string | null
          nom?: never
        }
        Relationships: []
      }
      v_referentiels_systeme: {
        Row: {
          categorie: string | null
          code: string | null
          id: string | null
          libelle: string | null
          metadata: Json | null
          ordre: number | null
        }
        ComputedFields: never
        Insert: {
          categorie?: string | null
          code?: string | null
          id?: string | null
          libelle?: string | null
          metadata?: Json | null
          ordre?: number | null
        }
        Update: {
          categorie?: string | null
          code?: string | null
          id?: string | null
          libelle?: string | null
          metadata?: Json | null
          ordre?: number | null
        }
        Relationships: []
      }
      v_workspace_organization_chart: {
        Row: {
          district_id: string | null
          district_name: string | null
          employee_gender: string | null
          employee_name: string | null
          employee_photo_url: string | null
          id: string | null
          manager_name: string | null
          manager_photo_url: string | null
          manager_profile_id: string | null
          profile_id: string | null
          rattachement_a_verifier: boolean | null
          region_id: string | null
          region_name: string | null
          reports_to_role: string | null
          role_code: string | null
          role_level: number | null
          role_name: string | null
          team_id: string | null
          team_name: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_workspace_organization_chart_with_contacts: {
        Row: {
          district_id: string | null
          district_name: string | null
          employee_email: string | null
          employee_gender: string | null
          employee_name: string | null
          employee_phone: string | null
          employee_photo_url: string | null
          id: string | null
          manager_name: string | null
          manager_photo_url: string | null
          manager_profile_id: string | null
          profile_id: string | null
          rattachement_a_verifier: boolean | null
          region_id: string | null
          region_name: string | null
          reports_to_role: string | null
          role_code: string | null
          role_level: number | null
          role_name: string | null
          team_id: string | null
          team_name: string | null
        }
        ComputedFields: never
        Relationships: []
      }
    }
    Functions: {
      _http_wait_json: {
        Args: { max_wait?: number; req: number }
        Returns: Json
      }
      acquisition_current_payment_state: {
        Args: { _acquisition_id: string }
        Returns: Json
      }
      acremap_save_measurement: {
        Args: {
          p_area_m2: number
          p_device_profile?: Json
          p_notes?: string
          p_parcelle_id: string
          p_perimeter_m: number
          p_points: Json
          p_qa?: Json
          p_trace: Json
        }
        Returns: string
      }
      acremap_save_plan: {
        Args: {
          p_config: Json
          p_measurement_id: string
          p_parcelle_id: string
          p_reference: string
          p_result: Json
        }
        Returns: Json
      }
      activate_client_lot_from_lot: {
        Args: {
          p_client_id: string
          p_date_activation?: string
          p_lot_id: string
        }
        Returns: Json
      }
      activity_journal_client_history: {
        Args: {
          p_action?: string
          p_client_id: string
          p_limit?: number
          p_offset?: number
          p_search?: string
        }
        Returns: {
          action_label: string
          actor_label: string
          detail: Json
          id: string
          module_label: string
          occurred_at: string
          summary: string
          total_count: number
        }[]
      }
      activity_journal_history:
        | {
            Args: { p_limit?: number; p_offset?: number }
            Returns: {
              action_label: string
              actor_label: string
              detail: Json
              id: string
              module_label: string
              occurred_at: string
              summary: string
            }[]
          }
        | {
            Args: {
              p_actor: string
              p_from: string
              p_limit: number
              p_module: string
              p_offset: number
              p_search: string
              p_to: string
            }
            Returns: {
              action_label: string
              actor_id: string
              actor_label: string
              detail: Json
              id: string
              module_label: string
              occurred_at: string
              summary: string
              total_count: number
            }[]
          }
      activity_journal_recent: {
        Args: { p_limit?: number }
        Returns: {
          action_label: string
          actor_label: string
          detail: Json
          id: string
          module_label: string
          occurred_at: string
          summary: string
        }[]
      }
      activity_journal_restore: {
        Args: { p_journal_id: string }
        Returns: Json
      }
      actualiser_statut_client: {
        Args: { p_client_id: string }
        Returns: string
      }
      admin_assign_requested_user_zone: {
        Args: {
          p_actor_user_id: string
          p_departement_geo_id: string
          p_district_id: string
          p_region_id: string
          p_role_code: string
          p_sous_prefecture_id: string
          p_user_id: string
        }
        Returns: undefined
      }
      admin_reset_client_portal_access: {
        Args: { p_actor_user_id: string; p_client_id: string }
        Returns: Json
      }
      admin_set_profile_active: {
        Args: { p_actif: boolean; p_user_id: string }
        Returns: {
          actif: boolean
          profile_id: string
          user_id: string
        }[]
      }
      admin_set_profile_active_authorized: {
        Args: { p_actif: boolean; p_actor_user_id: string; p_user_id: string }
        Returns: {
          actif: boolean
          profile_id: string
          user_id: string
        }[]
      }
      admin_set_user_roles_with_primary: {
        Args: { p_primary_role: string; p_roles: string[]; p_user_id: string }
        Returns: undefined
      }
      admin_set_user_roles_with_primary_authorized: {
        Args: {
          p_actor_user_id: string
          p_primary_role: string
          p_roles: string[]
          p_user_id: string
        }
        Returns: undefined
      }
      admin_sync_account_request_profile: {
        Args: { p_actor_user_id: string; p_request_id: string }
        Returns: string
      }
      admin_update_login_identity_authorized: {
        Args: {
          p_actor_user_id: string
          p_email: string
          p_user_id: string
          p_username: string
        }
        Returns: undefined
      }
      admin_update_profile_from_account_request: {
        Args: {
          p_actor_user_id: string
          p_email: string
          p_nom_complet: string
          p_password_change_required: boolean
          p_photo_url: string
          p_poste: string
          p_telephone: string
          p_telephone_indicatif: string
          p_telephone_local: string
          p_user_id: string
          p_username: string
        }
        Returns: undefined
      }
      admin_update_user_profile_authorized: {
        Args: {
          p_actor_user_id: string
          p_primary_role?: string
          p_profile_data: Json
          p_profile_id: string
          p_sync_zone?: boolean
          p_update_roles?: boolean
          p_zone_id?: string
          p_zone_type?: string
        }
        Returns: Json
      }
      admin_update_username_authorized: {
        Args: { p_actor_user_id: string; p_user_id: string; p_username: string }
        Returns: undefined
      }
      agricapital_maintenance_cleanup: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      allocate_acquisition_lot: {
        Args: {
          p_acquisition_id: string
          p_lot_id: string
          p_notes?: string
          p_surface_ha?: number
        }
        Returns: Json
      }
      annuaire_staff: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          created_at: string
          departement: string
          district_id: string
          email: string
          equipe_id: string
          id: string
          nom_complet: string
          photo_url: string
          poste: string
          region_id: string
          telephone: string
          user_id: string
          username: string
          whatsapp: string
        }[]
      }
      assert_agricapital_phone: {
        Args: { p_label?: string; p_value: string }
        Returns: string
      }
      assign_profile_to_equipe: {
        Args: { p_equipe_id: string; p_profile_id: string }
        Returns: undefined
      }
      assign_sp_code: { Args: { _sp_id: string }; Returns: string }
      calculer_commission_paiement: {
        Args: { p_paiement_id: string }
        Returns: undefined
      }
      can_access_decision_center: {
        Args: { required_permission?: string }
        Returns: boolean
      }
      can_supervise_leads: { Args: { _user_id: string }; Returns: boolean }
      can_view_decision_proposal: {
        Args: { target_id: string }
        Returns: boolean
      }
      cleanup_expired_otp: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      cleanup_rate_limits: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      client_should_be_active: { Args: { _id: string }; Returns: boolean }
      compute_commission_for_paiement: {
        Args: { p_paiement_id: string }
        Returns: undefined
      }
      consume_contract_share_otp: {
        Args: { p_email: string; p_otp_hash: string; p_token_hash: string }
        Returns: Json
      }
      contract_workflow_can_access_client: {
        Args: { p_client_id: string; p_user_id: string }
        Returns: boolean
      }
      convert_independent_service_quote_to_invoice: {
        Args: { p_quote_id: string }
        Returns: {
          amount_due: number
          amount_paid: number
          created_at: string
          created_by: string | null
          currency: string
          id: string
          invoice_number: string
          issued_at: string
          proforma_id: string
          status: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "independent_service_invoices"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      convert_lead_to_prospect: { Args: { _lead_id: string }; Returns: string }
      convert_prospect_to_client: {
        Args: { _prospect_id: string }
        Returns: string
      }
      create_client_acquisition: {
        Args: {
          p_client_id: string
          p_formule_code: string
          p_lot_id?: string
          p_mode_paiement?: string
          p_notes?: string
          p_offre_id: string
          p_parcelle_id?: string
          p_superficie_ha: number
        }
        Returns: Json
      }
      create_client_refund_request: {
        Args: {
          p_client_id: string
          p_mode_remboursement: string
          p_montant: number
          p_motif: string
          p_numero_compte: string
          p_paiement_id: string
        }
        Returns: Json
      }
      create_paiement_initial: { Args: { _client_id: string }; Returns: string }
      crm_bonus_offer_code: {
        Args: { p_famille: string; p_formule: string; p_offre: string }
        Returns: string
      }
      crm_current_user_has_app_permission: {
        Args: { required_code: string }
        Returns: boolean
      }
      crm_current_user_permissions: {
        Args: Record<PropertyKey, never>
        Returns: string[]
      }
      crm_dashboard_kpis: { Args: Record<PropertyKey, never>; Returns: Json }
      crm_is_current_user_contract_client: {
        Args: { p_contract_id: string }
        Returns: boolean
      }
      crm_normalize_phone_e164: {
        Args: { p_dial_code?: string; p_value: string }
        Returns: string
      }
      crm_notification_family_name: {
        Args: { p_fallback?: string; p_full_name: string; p_nom: string }
        Returns: string
      }
      crm_set_role_permissions: {
        Args: { p_permission_codes: string[]; p_role_code: string }
        Returns: Json
      }
      crm_set_user_permission_override: {
        Args: {
          _effect: string
          _permission_code: string
          _reason?: string
          _target_user_id: string
        }
        Returns: undefined
      }
      crm_user_app_permissions: {
        Args: { _user_id: string }
        Returns: string[]
      }
      crm_user_has_app_permission: {
        Args: { _required_code: string; _user_id: string }
        Returns: boolean
      }
      crm_user_is_client_portal_user: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      current_profile_id: { Args: Record<PropertyKey, never>; Returns: string }
      current_user_has_app_permission: {
        Args: { required_code: string }
        Returns: boolean
      }
      decision_center_can_read_proposal: {
        Args: {
          p_department: string
          p_district: string
          p_region: string
          p_scope: string
          p_target_role_code: string
          p_target_user_id: string
        }
        Returns: boolean
      }
      decision_center_is_executive: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      decision_center_is_pdg: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      delete_portal_staff_message: {
        Args: { p_message_id: string }
        Returns: boolean
      }
      edit_portal_staff_message: {
        Args: { p_body: string; p_message_id: string }
        Returns: boolean
      }
      ensure_client_contracts: {
        Args: { _client_id: string }
        Returns: undefined
      }
      ensure_technical_preceding_steps: {
        Args: { p_plantation_id: string; p_reference_date?: string }
        Returns: number
      }
      finalize_contract_approval: {
        Args: {
          p_actor_id: string
          p_comment?: string
          p_contract_id: string
          p_decision: string
        }
        Returns: Json
      }
      finalize_contract_approval_with_artifact: {
        Args: {
          p_actor_id: string
          p_comment?: string
          p_contract_id: string
          p_decision: string
          p_document_sha256?: string
          p_finalized_document_path?: string
          p_verification_code?: string
        }
        Returns: Json
      }
      finalize_contract_approval_with_digest: {
        Args: {
          p_actor_id: string
          p_comment?: string
          p_contract_id: string
          p_decision: string
          p_document_sha256?: string
        }
        Returns: Json
      }
      finalize_independent_service_payment: {
        Args: {
          p_payment_id: string
          p_provider_amount: number
          p_provider_payload?: Json
          p_transaction_id: string
        }
        Returns: {
          amount: number
          checkout_url: string | null
          created_at: string
          currency: string
          id: string
          idempotency_key: string
          invoice_id: string
          provider: string
          provider_payload: NonNullable<Json>
          provider_transaction_id: string | null
          status: string
          updated_at: string
          verified_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "independent_service_payments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      finalize_portal_payment: {
        Args: {
          _metadata?: Json
          _paiement_id: string
          _provider_amount?: number
          _transaction_id?: string
          _validated_at?: string
        }
        Returns: Json
      }
      finalize_public_acquisition: {
        Args: {
          p_client_id: string
          p_contract_id: string
          p_files: Json
          p_system_user: string
        }
        Returns: Json
      }
      finance_bulk_review_expense_requests: {
        Args: {
          p_comment?: string
          p_decision: string
          p_request_ids: string[]
        }
        Returns: Json
      }
      finance_can_manage: { Args: Record<PropertyKey, never>; Returns: boolean }
      finance_can_manage_payroll: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      finance_can_manage_salary_profiles: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      finance_can_view: { Args: Record<PropertyKey, never>; Returns: boolean }
      finance_can_view_payroll: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      finance_create_associate_movement: {
        Args: {
          p_amount: number
          p_associate_id: string
          p_movement_date: string
          p_movement_type: string
          p_notes?: string
          p_reference?: string
        }
        Returns: string
      }
      finance_create_expense: {
        Args: {
          p_amount: number
          p_category: string
          p_client_id?: string
          p_description?: string
          p_expense_date: string
          p_is_direct_cost?: boolean
          p_plantation_id?: string
          p_profile_id?: string
          p_proof_mime_type?: string
          p_proof_name?: string
          p_proof_path?: string
        }
        Returns: string
      }
      finance_create_manual_entry: {
        Args: {
          p_amount: number
          p_contact_phone?: string
          p_notes?: string
          p_payment_method?: string
          p_proof_name?: string
          p_proof_path?: string
          p_reference?: string
          p_source_name: string
          p_source_type: string
          p_transaction_date: string
        }
        Returns: string
      }
      finance_create_planned_expense: {
        Args: {
          p_amount: number
          p_beneficiary_name?: string
          p_beneficiary_phone?: string
          p_category: string
          p_description?: string
          p_due_date?: string
          p_expense_date: string
          p_is_direct_cost?: boolean
          p_profile_id?: string
          p_proof_mime_type?: string
          p_proof_name?: string
          p_proof_path?: string
        }
        Returns: string
      }
      finance_delete_associate_movement: {
        Args: { p_movement_id: string }
        Returns: Json
      }
      finance_delete_expense: { Args: { p_expense_id: string }; Returns: Json }
      finance_delete_manual_transaction: {
        Args: { p_transaction_id: string }
        Returns: Json
      }
      finance_delete_planned_expense: {
        Args: { p_expense_id: string }
        Returns: Json
      }
      finance_generate_commission_payouts: {
        Args: { p_period_end: string; p_period_start: string }
        Returns: number
      }
      finance_generate_payroll_run: {
        Args: { p_period_end: string; p_period_start: string }
        Returns: string
      }
      finance_list_active_profiles: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          email: string
          id: string
          nom_complet: string
          poste: string
          relation_rh: string
          salaire_base: number
        }[]
      }
      finance_mark_commission_payout_paid: {
        Args: {
          p_mode_paiement: string
          p_preuve_paiement_url?: string
          p_reference: string
          p_versement_id: string
        }
        Returns: undefined
      }
      finance_payout_approve: {
        Args: { p_payout_id: string }
        Returns: {
          amount: number
          approved_at: string | null
          approved_by: string | null
          batch_id: string | null
          beneficiary_id: string
          cancelled_at: string | null
          category: string
          created_at: string
          created_by: string | null
          currency: string
          failure_reason: string | null
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          notification_error: string | null
          notification_status: string
          paid_at: string | null
          payment_method: string
          processed_at: string | null
          profile_id: string | null
          provider_code: string
          provider_fee: number
          provider_reference: string | null
          provider_transaction_id: string | null
          reason: string
          reference: string
          source_id: string | null
          source_kind: string | null
          status: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "finance_payouts"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      finance_payout_approve_batch: {
        Args: { p_batch_id: string }
        Returns: number
      }
      finance_payout_create_batch: {
        Args: {
          p_amount: number
          p_category: string
          p_payment_method?: string
          p_profile_ids: string[]
          p_provider_code?: string
          p_reason: string
        }
        Returns: string
      }
      finance_payout_create_payroll_batch: {
        Args: {
          p_payment_method?: string
          p_payroll_run_id: string
          p_provider_code?: string
        }
        Returns: string
      }
      finance_payout_list_profiles: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          email: string
          id: string
          nom: string
          nom_complet: string
          poste: string
          prenoms: string
          telephone: string
        }[]
      }
      finance_payout_record_manual_success: {
        Args: {
          p_payment_method?: string
          p_payout_id: string
          p_provider_reference: string
          p_provider_transaction_id?: string
        }
        Returns: {
          amount: number
          approved_at: string | null
          approved_by: string | null
          batch_id: string | null
          beneficiary_id: string
          cancelled_at: string | null
          category: string
          created_at: string
          created_by: string | null
          currency: string
          failure_reason: string | null
          id: string
          idempotency_key: string
          metadata: NonNullable<Json>
          notification_error: string | null
          notification_status: string
          paid_at: string | null
          payment_method: string
          processed_at: string | null
          profile_id: string | null
          provider_code: string
          provider_fee: number
          provider_reference: string | null
          provider_transaction_id: string | null
          reason: string
          reference: string
          source_id: string | null
          source_kind: string | null
          status: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "finance_payouts"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      finance_payroll_mark_paid:
        | {
            Args: {
              p_payment_method: string
              p_payment_proof_url?: string
              p_payment_reference: string
              p_run_id: string
            }
            Returns: undefined
          }
        | {
            Args: {
              p_fee_applied?: boolean
              p_payment_method: string
              p_payment_proof_mime_type?: string
              p_payment_proof_name?: string
              p_payment_proof_url?: string
              p_payment_reference: string
              p_run_id: string
            }
            Returns: undefined
          }
      finance_personal_budget_admin_report: {
        Args: { p_month?: string }
        Returns: {
          allocated: number
          beneficiary: string
          consumed: number
          job_title: string
          justified: number
          profile_id: string
          remaining: number
          transferred: number
          unjustified: number
        }[]
      }
      finance_personal_budget_allocate: {
        Args: {
          p_amount: number
          p_period_end: string
          p_period_start: string
          p_profile_id: string
          p_reason: string
        }
        Returns: string
      }
      finance_personal_budget_decide: {
        Args: {
          p_decision: string
          p_movement_id: string
          p_movement_type: string
        }
        Returns: Json
      }
      finance_personal_budget_monthly: {
        Args: { p_month?: string }
        Returns: {
          allocated: number
          available: number
          justified: number
          received: number
          spent: number
          transferred: number
          unjustified: number
        }[]
      }
      finance_personal_budget_summary: {
        Args: { p_month?: string }
        Returns: Json
      }
      finance_personal_budget_transfer: {
        Args: {
          p_amount: number
          p_payment_method?: string
          p_proof_path?: string
          p_reason: string
          p_recipient_profile_id: string
          p_transaction_reference?: string
        }
        Returns: string
      }
      finance_record_commission_payment: {
        Args: {
          p_amount: number
          p_commission_ids: string[]
          p_payment_date: string
          p_payment_method: string
          p_profile_id: string
          p_reference?: string
        }
        Returns: string
      }
      finance_record_commission_payout_payment: {
        Args: {
          p_mode_paiement: string
          p_montant: number
          p_preuve_paiement_url?: string
          p_reference: string
          p_versement_id: string
        }
        Returns: Json
      }
      finance_register_expense_payment:
        | {
            Args: {
              p_amount: number
              p_expense_id: string
              p_paid_at: string
              p_payment_method?: string
              p_proof_name?: string
              p_proof_path?: string
              p_reference?: string
            }
            Returns: string
          }
        | {
            Args: {
              p_amount: number
              p_expense_id: string
              p_fee_applied: boolean
              p_payment_date: string
              p_payment_method: string
              p_proof_name: string
              p_proof_path: string
              p_reference: string
              p_request_id: string
            }
            Returns: Json
          }
      finance_review_expense_request: {
        Args: { p_comment?: string; p_decision: string; p_request_id: string }
        Returns: Json
      }
      finance_save_paid_expense: {
        Args: {
          p_amount: number
          p_client_id: string
          p_description: string
          p_expense_category: string
          p_expense_date: string
          p_expense_id: string
          p_fee_amount: number
          p_fee_applied: boolean
          p_gross_amount: number
          p_is_direct_cost: boolean
          p_payment_method: string
          p_plantation_id: string
          p_profile_id: string
          p_proof_mime_type: string
          p_proof_name: string
          p_proof_path: string
          p_reference: string
          p_supplier_name: string
        }
        Returns: Json
      }
      finance_submit_expense_request: {
        Args: {
          p_amount: number
          p_beneficiary?: string
          p_category: string
          p_client_id?: string
          p_description: string
          p_expense_date: string
          p_fee_amount?: number
          p_fee_applied?: boolean
          p_gross_amount?: number
          p_is_direct_cost?: boolean
          p_payment_method?: string
          p_plantation_id?: string
          p_profile_id?: string
          p_proof_mime_types?: Json
          p_proof_names?: Json
          p_proof_paths?: Json
          p_reference?: string
          p_request_id?: string
        }
        Returns: string
      }
      finance_update_associate_movement: {
        Args: {
          p_amount: number
          p_associate_id: string
          p_movement_date: string
          p_movement_id: string
          p_movement_type: string
          p_notes?: string
          p_reference?: string
        }
        Returns: string
      }
      finance_update_expense: {
        Args: {
          p_amount: number
          p_category: string
          p_client_id?: string
          p_description?: string
          p_expense_date: string
          p_expense_id: string
          p_is_direct_cost?: boolean
          p_plantation_id?: string
          p_profile_id?: string
          p_proof_mime_type?: string
          p_proof_name?: string
          p_proof_path?: string
        }
        Returns: string
      }
      finance_update_expense_payment: {
        Args: {
          p_amount: number
          p_fee_applied?: boolean
          p_paid_at: string
          p_payment_id: string
          p_payment_method: string
          p_proof_name?: string
          p_proof_path?: string
          p_reference?: string
        }
        Returns: Json
      }
      finance_update_manual_entry: {
        Args: {
          p_amount: number
          p_contact_phone?: string
          p_label: string
          p_notes?: string
          p_payment_method?: string
          p_proof_name?: string
          p_proof_path?: string
          p_reference?: string
          p_source_type: string
          p_transaction_date: string
          p_transaction_id: string
        }
        Returns: string
      }
      finance_update_planned_expense: {
        Args: {
          p_amount: number
          p_beneficiary_name?: string
          p_beneficiary_phone?: string
          p_category: string
          p_description?: string
          p_due_date?: string
          p_expense_date: string
          p_expense_id: string
          p_is_direct_cost?: boolean
          p_profile_id?: string
          p_proof_mime_type?: string
          p_proof_name?: string
          p_proof_path?: string
        }
        Returns: string
      }
      finance_validate_commission_payout: {
        Args: { p_versement_id: string }
        Returns: undefined
      }
      finance_validate_payroll_run: {
        Args: { p_run_id: string }
        Returns: undefined
      }
      generate_client_id:
        | { Args: Record<PropertyKey, never>; Returns: string }
        | { Args: { p_type_client: string }; Returns: string }
      generate_parcelle_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      generate_plantation_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      generate_proprietaire_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      get_available_team_members: {
        Args: { p_equipe_id: string }
        Returns: {
          equipe_id: string
          id: string
          nom_complet: string
          roles: string[]
          user_id: string
        }[]
      }
      get_client_effective_pi: { Args: { _client_id: string }; Returns: number }
      get_commercial_directory: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          email: string
          nom_complet: string
          profile_id: string
          roles: string[]
          user_id: string
        }[]
      }
      get_crm_status_catalog: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_database_schema: { Args: Record<PropertyKey, never>; Returns: Json }
      get_default_commercial_for_client: {
        Args: { _current_user?: string }
        Returns: string
      }
      get_lead_commercial_for_conversion: {
        Args: { _lead_id: string }
        Returns: string
      }
      get_team_directory_for_current_user: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          created_at: string
          district_id: string
          id: string
          nom: string
          photo_url: string
          region_id: string
          region_nom: string
          responsable_id: string
          type_equipe: string
          zone_couverture: string
        }[]
      }
      get_team_member_counts: {
        Args: Record<PropertyKey, never>
        Returns: {
          effectif: number
          equipe_id: string
        }[]
      }
      get_team_member_details: {
        Args: { p_equipe_id: string }
        Returns: {
          actif: boolean
          id: string
          nom_complet: string
          roles: string[]
          telephone: string
          user_id: string
        }[]
      }
      get_team_options_for_department: {
        Args: { p_departement: string }
        Returns: Json
      }
      get_team_responsible_candidates:
        | {
            Args: { p_team_type: string }
            Returns: {
              id: string
              nom_complet: string
              roles: string[]
              user_id: string
            }[]
          }
        | {
            Args: { p_region_id: string; p_team_type: string }
            Returns: {
              id: string
              nom_complet: string
              roles: string[]
              user_id: string
            }[]
          }
      get_technician_directory: {
        Args: Record<PropertyKey, never>
        Returns: {
          equipe_id: string
          nom_complet: string
          profile_id: string
          region_id: string
          user_id: string
        }[]
      }
      has_role: { Args: { _role: string; _user_id: string }; Returns: boolean }
      internal_can_manage_conversation_members: {
        Args: { p_conversation_id: string }
        Returns: boolean
      }
      internal_can_read_meeting: {
        Args: { p_meeting_id: string }
        Returns: boolean
      }
      internal_create_conversation: {
        Args: {
          p_conversation_type: string
          p_member_profile_ids: string[]
          p_title: string
        }
        Returns: {
          conversation_type: string
          created_by_profile_id: string
          id: string
          last_message_at: string
          title: string
        }[]
      }
      internal_create_meeting: {
        Args: {
          p_agenda: string
          p_description: string
          p_ends_at: string
          p_join_url: string
          p_participant_profile_ids: string[]
          p_provider_room_id: string
          p_starts_at: string
          p_title: string
        }
        Returns: {
          agenda: string
          created_by_profile_id: string
          description: string
          ends_at: string
          id: string
          join_url: string
          provider: string
          starts_at: string
          status: string
          title: string
        }[]
      }
      internal_current_profile_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      internal_delete_message: {
        Args: { p_message_id: string }
        Returns: boolean
      }
      internal_edit_message: {
        Args: { p_body: string; p_message_id: string }
        Returns: boolean
      }
      internal_is_conversation_creator: {
        Args: { p_conversation_id: string }
        Returns: boolean
      }
      internal_is_conversation_member: {
        Args: { p_conversation_id: string }
        Returns: boolean
      }
      internal_is_conversation_owner: {
        Args: { p_conversation_id: string }
        Returns: boolean
      }
      internal_mark_messages_read: {
        Args: { p_conversation_id: string; p_message_ids: string[] }
        Returns: number
      }
      internal_send_message: {
        Args: {
          p_attachments?: Json
          p_body: string
          p_conversation_id: string
          p_message_type?: string
        }
        Returns: {
          conversation_id: string
          created_at: string
          id: string
          sender_profile_id: string
        }[]
      }
      internal_update_meeting: {
        Args: {
          p_agenda: string
          p_description: string
          p_ends_at: string
          p_meeting_id: string
          p_starts_at: string
          p_title: string
        }
        Returns: {
          agenda: string | null
          created_at: string
          created_by_profile_id: string
          description: string | null
          ends_at: string
          id: string
          join_url: string | null
          provider: string
          provider_room_id: string | null
          starts_at: string
          status: string
          title: string
          updated_at: string
          visibility: string
        }
        SetofOptions: {
          from: "*"
          to: "internal_meetings"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      is_admin: { Args: { _user_id: string }; Returns: boolean }
      is_decision_executive: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      is_finance_staff: { Args: { _user_id: string }; Returns: boolean }
      is_rh: { Args: { _user_id: string }; Returns: boolean }
      is_staff: { Args: { _user_id: string }; Returns: boolean }
      list_assignable_technicians: {
        Args: Record<PropertyKey, never>
        Returns: {
          equipe_id: string
          id: string
          nom_complet: string
          region_id: string
          user_id: string
        }[]
      }
      list_public_recruiters: {
        Args: {
          p_departement_id?: string
          p_district_id?: string
          p_region_id?: string
          p_sous_prefecture_id?: string
        }
        Returns: {
          nom_complet: string
          poste: string
          user_id: string
        }[]
      }
      list_visible_portfolio_profiles: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          equipe: Json
          equipe_id: string
          id: string
          nom_complet: string
          poste: string
          region_id: string
          roles: string[]
          team_memberships: Json
          telephone: string
          user_id: string
        }[]
      }
      mail_auto_reply_claim_uid: {
        Args: {
          p_mailbox_id: string
          p_owner_user_id: string
          p_secret: string
          p_sender_email?: string
          p_subject?: string
          p_uid: number
        }
        Returns: string
      }
      mail_auto_reply_finish_uid: {
        Args: {
          p_error?: string
          p_mailbox_id: string
          p_secret: string
          p_status: string
          p_uid: number
        }
        Returns: undefined
      }
      mail_auto_reply_release: {
        Args: { p_secret: string }
        Returns: undefined
      }
      mail_claim_auto_reply_mailboxes: {
        Args: { p_secret: string }
        Returns: {
          auto_reply_body: string
          auto_reply_enabled_at: string
          auto_reply_last_uid: number
          auto_reply_subject: string
          display_name: string
          email_address: string
          id: string
          imap_host: string
          imap_port: number
          owner_user_id: string
          password_ciphertext: string
          password_iv: string
          password_tag: string
          signature_html: string
          smtp_port: number
          smtp_secure: boolean
        }[]
      }
      mail_claim_direction_forward_mailbox: {
        Args: { p_secret: string }
        Returns: {
          alias_email: string
          display_name: string
          email_address: string
          enabled_at: string
          id: string
          imap_host: string
          imap_port: number
          last_uid: number
          member_emails: string[]
          owner_user_id: string
          password_ciphertext: string
          password_iv: string
          password_tag: string
          smtp_port: number
          smtp_secure: boolean
        }[]
      }
      mail_claim_due_scheduled_messages: {
        Args: { p_secret: string }
        Returns: {
          attachments: Json
          bcc_addresses: Json
          cc_addresses: Json
          display_name: string
          email_address: string
          envelope_to_addresses: string[]
          html_body: string
          id: string
          mailbox_id: string
          owner_user_id: string
          password_ciphertext: string
          password_iv: string
          password_tag: string
          smtp_host: string
          smtp_port: number
          smtp_secure: boolean
          subject: string
          text_body: string
          to_addresses: Json
        }[]
      }
      mail_direction_forward_mark: {
        Args: {
          p_advance?: boolean
          p_error?: string
          p_mailbox_id: string
          p_secret: string
          p_sender?: string
          p_status: string
          p_subject?: string
          p_uid: number
        }
        Returns: undefined
      }
      mail_direction_forward_release: {
        Args: { p_mailbox_id: string; p_secret: string }
        Returns: undefined
      }
      mail_finish_scheduled_message: {
        Args: {
          p_error?: string
          p_message_id: string
          p_secret: string
          p_status: string
        }
        Returns: undefined
      }
      mailbox_record_incoming_notifications: {
        Args: { p_folder: string; p_mailbox_id: string; p_messages: Json }
        Returns: number
      }
      mark_all_notifications_read: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      mark_notification_read: {
        Args: { p_notification_id: string }
        Returns: number
      }
      mark_overdue_payments: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      mark_portail_message_read: {
        Args: { p_client_id?: string; p_message_id: string }
        Returns: undefined
      }
      normalize_agricapital_phone: {
        Args: { p_value: string }
        Returns: string
      }
      notification_claim_send_guard:
        | {
            Args: { p_channel: string; p_content: string; p_recipient: string }
            Returns: boolean
          }
        | {
            Args: {
              p_channel: string
              p_content: string
              p_recipient: string
              p_scope: string
            }
            Returns: boolean
          }
      notification_emit_event: {
        Args: { _context: Json; _event: string }
        Returns: undefined
      }
      notification_finish_send_guard:
        | {
            Args: {
              p_channel: string
              p_content: string
              p_message_id?: string
              p_recipient: string
            }
            Returns: undefined
          }
        | {
            Args: {
              p_channel: string
              p_content: string
              p_message_id: string
              p_recipient: string
              p_scope: string
            }
            Returns: undefined
          }
      notification_get_internal_secret: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      notification_release_send_guard:
        | {
            Args: { p_channel: string; p_content: string; p_recipient: string }
            Returns: undefined
          }
        | {
            Args: {
              p_channel: string
              p_content: string
              p_recipient: string
              p_scope: string
            }
            Returns: undefined
          }
      notification_resolve_recipients: {
        Args: { _criteres?: Json }
        Returns: {
          email: string
          nom_complet: string
          offre_code: string
          offre_id: string
          offre_nom: string
          role_code: string
          source_id: string
          source_type: string
          telephone: string
          user_id: string
        }[]
      }
      notification_resolve_recipients_target: {
        Args: { _criteres?: Json }
        Returns: {
          email: string
          nom_complet: string
          source_id: string
          source_type: string
          telephone: string
          user_id: string
          whatsapp: string
        }[]
      }
      notification_vapid_config: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      notify_hierarchy: {
        Args: {
          p_data?: Json
          p_message: string
          p_title: string
          p_type: string
        }
        Returns: undefined
      }
      offre_echeancier_effectif: {
        Args: { _offre_id: string }
        Returns: {
          annee: number
          mensualite_par_ha: number
          mois: number
          mois_debut: number
          mois_fin: number
          total_periode_par_ha: number
        }[]
      }
      offre_prix_effectif: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          mensualite_base: number
          mensualite_effective: number
          montant_total_base: number
          montant_total_effectif: number
          nom: string
          offre_id: string
          pi_base: number
          pi_effectif: number
          promotion_cible: string
          promotion_id: string
          promotion_nom: string
          reduction_montant: number
          reduction_pct: number
        }[]
      }
      paiement_alert_roles: {
        Args: {
          _data: Json
          _dedupe: string
          _msg: string
          _roles: string[]
          _title: string
          _type: string
        }
        Returns: undefined
      }
      paiement_decider: {
        Args: { _decision: string; _motif?: string; _paiement_id: string }
        Returns: string
      }
      paiements_emettre_rappels: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      pdg_delete_payroll_draft: {
        Args: { p_run_id: string }
        Returns: undefined
      }
      portal_client_daily_rate: {
        Args: { _at_date?: string; _client_id: string }
        Returns: number
      }
      portal_current_payment_state: {
        Args: { _client_id: string }
        Returns: Json
      }
      portal_days_for_amount: {
        Args: { _amount: number; _client_id: string; _plantation_id: string }
        Returns: number
      }
      portal_plantation_payment_state: {
        Args: { _client_id: string; _plantation_id: string }
        Returns: Json
      }
      portal_public_references: {
        Args: Record<PropertyKey, never>
        Returns: {
          categorie: string
          code: string
          libelle: string
          metadata: Json
          ordre: number
        }[]
      }
      prepare_independent_service_payment: {
        Args: {
          p_amount: number
          p_idempotency_key: string
          p_invoice_id: string
        }
        Returns: {
          amount: number
          checkout_url: string | null
          created_at: string
          currency: string
          id: string
          idempotency_key: string
          invoice_id: string
          provider: string
          provider_payload: NonNullable<Json>
          provider_transaction_id: string | null
          status: string
          updated_at: string
          verified_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "independent_service_payments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      rachater_monnaie_client: {
        Args: { p_client_id: string; p_jours: number }
        Returns: number
      }
      racheter_monnaie_client: {
        Args: { p_client_id: string; p_jours: number }
        Returns: number
      }
      reassign_intervention: {
        Args: { _intervention_id: string; _new_profile_id: string }
        Returns: undefined
      }
      reassign_lead: {
        Args: { _lead_id: string; _motif?: string; _new_owner: string }
        Returns: undefined
      }
      reassign_report: {
        Args: { _new_profile_id: string; _report_id: string }
        Returns: undefined
      }
      reassign_ticket: {
        Args: { _new_profile_id: string; _ticket_id: string }
        Returns: undefined
      }
      recalculer_bonus_commerciaux_mensuels: {
        Args: { p_mois?: string }
        Returns: undefined
      }
      recalculer_commissions_depuis_grille: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      recalculer_parametres_financiers_client: {
        Args: { _client_id: string }
        Returns: undefined
      }
      recalculer_portefeuilles_commissions: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      recompute_contrat_totaux: {
        Args: { _client_id: string }
        Returns: undefined
      }
      recompute_pending_pi: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      recompute_profile_coverage: {
        Args: { _user_id: string }
        Returns: undefined
      }
      reconcile_lead_prospect_client_links: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      reconcile_user_role_coverage: {
        Args: { _user_id: string }
        Returns: undefined
      }
      refresh_client_account_activation: {
        Args: { _client_id: string }
        Returns: undefined
      }
      refresh_client_arrears: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      register_additional_client_lot: {
        Args: { p_client_id: string; p_lot_id: string; p_notes?: string }
        Returns: Json
      }
      register_beneficiaire_particulier: {
        Args: {
          p_beneficiaire: Json
          p_documents?: Json
          p_parcelle: Json
          p_plantation: Json
          p_proprietaire: Json
        }
        Returns: Json
      }
      remove_profile_from_equipe: {
        Args: { p_equipe_id: string; p_profile_id: string }
        Returns: undefined
      }
      resolve_login_email: { Args: { _identifier: string }; Returns: string }
      resolve_technicien_zone: {
        Args: { p_plantation_id: string }
        Returns: string
      }
      resolve_username_email: { Args: { _username: string }; Returns: string }
      resubmit_returned_acquisition: {
        Args: {
          p_acquisition_id: string
          p_notes?: string
          p_superficie_ha: number
        }
        Returns: string
      }
      review_acquisition_validation: {
        Args: { p_acquisition_id: string; p_action: string; p_comment?: string }
        Returns: Json
      }
      review_client_validation: {
        Args: { p_action: string; p_client_id: string; p_comment?: string }
        Returns: Json
      }
      review_proprietaire_validation: {
        Args: {
          p_action: string
          p_comment?: string
          p_proprietaire_id: string
        }
        Returns: Json
      }
      save_beneficiaire_document: {
        Args: {
          p_categorie: string
          p_client_id: string
          p_document_type: string
          p_fichier_url: string
          p_libelle: string
          p_parcelle_id?: string
          p_plantation_id?: string
          p_proprietaire_id?: string
          p_storage_bucket: string
          p_storage_path: string
        }
        Returns: string
      }
      senndo_get_secret: { Args: { p_name: string }; Returns: string }
      senndo_store_secret: {
        Args: { p_name: string; p_value: string }
        Returns: undefined
      }
      set_user_primary_zone_assignment: {
        Args: { p_user_id: string; p_zone_id: string; p_zone_type: string }
        Returns: undefined
      }
      simuler_paiement_fractionne: {
        Args: { _client_id: string; _montant: number }
        Returns: {
          jours_couverts: number
          periode_debut: string
          periode_fin: string
          phase: string
          taux_journalier: number
        }[]
      }
      submit_contract_for_approval: {
        Args: { p_contract_id: string; p_steps: Json }
        Returns: Json
      }
      submit_public_acquisition: { Args: { p_form: Json }; Returns: Json }
      submit_public_client_intake: {
        Args: {
          p_client_payload: Json
          p_commercial_phone: string
          p_referrer?: Json
          p_representant?: Json
        }
        Returns: Json
      }
      sync_anstat_admin_2021: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      sync_owner_plantation_for_shared_parcel: {
        Args: {
          p_actor?: string
          p_parcelle_id: string
          p_proprietaire_id: string
        }
        Returns: string
      }
      sync_profile_poste: { Args: { _user_id: string }; Returns: undefined }
      transfer_agricapital_plantation: {
        Args: { p_client_id: string; p_plantation_id: string }
        Returns: Json
      }
      update_beneficiaire_particulier: {
        Args: {
          p_beneficiaire: Json
          p_client_id: string
          p_superficie_ha: number
        }
        Returns: Json
      }
      update_configurations_systeme_batch: {
        Args: { p_changes: Json }
        Returns: number
      }
      update_independent_service_quote: {
        Args: {
          p_items: Json
          p_observations: string
          p_quote_id: string
          p_title: string
        }
        Returns: {
          accepted_at: string | null
          archived_at: string | null
          assigned_commercial_id: string | null
          client_email: string | null
          client_id: string
          client_locality: string | null
          client_name: string
          client_phone: string
          client_type: string
          completed_at: string | null
          created_at: string
          created_by: string | null
          currency: string
          id: string
          issued_at: string | null
          observations: string | null
          pdf_path: string | null
          previous_version_id: string | null
          reference: string
          refused_at: string | null
          status: string
          subtotal: number
          tax_amount: number
          title: string | null
          total_amount: number
          updated_at: string
          updated_by: string | null
          valid_until: string | null
          version: number
        }
        SetofOptions: {
          from: "*"
          to: "independent_service_proformas"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      user_can_assign_app_role: {
        Args: { p_actor_user_id: string; p_role_code: string }
        Returns: boolean
      }
      user_can_assign_team_to_department: {
        Args: { p_departement: string; p_equipe_id: string }
        Returns: boolean
      }
      user_can_manage_admin_action: {
        Args: {
          p_action: string
          p_actor_user_id: string
          p_target_user_id: string
        }
        Returns: boolean
      }
      user_can_supervise_leads: { Args: { _user_id: string }; Returns: boolean }
      username_available: { Args: { _username: string }; Returns: boolean }
      validate_proprietaire_foncier: {
        Args: { _decision: string; _notes?: string; _proprietaire_id: string }
        Returns: Json
      }
      verifier_carte: {
        Args: { _code: string }
        Returns: {
          date_delivrance: string
          date_expiration: string
          email: string
          matricule: string
          nom_complet: string
          photo_bucket: string
          photo_url: string
          poste: string
          role_code: string
          role_label: string
          statut: string
          telephone: string
          type_contrat: string
          valide: boolean
        }[]
      }
      verify_contract_template_seed_secret: {
        Args: { p_secret: string }
        Returns: boolean
      }
      workspace_can_edit_document: {
        Args: { p_document_id: string }
        Returns: boolean
      }
      workspace_can_manage_finance: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      workspace_can_read_document: {
        Args: { p_document_id: string }
        Returns: boolean
      }
      workspace_create_external_meeting_invite: {
        Args: {
          p_expires_at?: string
          p_invitee_email?: string
          p_invitee_name?: string
          p_meeting_id: string
          p_token_hash: string
        }
        Returns: string
      }
      workspace_current_profile_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      workspace_dispatch_due_reminders: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      workspace_event_has_participant: {
        Args: { p_event_id: string; p_profile_id: string }
        Returns: boolean
      }
      workspace_event_is_owner: {
        Args: { p_event_id: string; p_profile_id: string }
        Returns: boolean
      }
      workspace_list_collaborators: {
        Args: Record<PropertyKey, never>
        Returns: {
          email: string
          id: string
          nom_complet: string
          poste: string
        }[]
      }
      workspace_list_collaborators_with_roles: {
        Args: Record<PropertyKey, never>
        Returns: {
          email: string
          id: string
          nom_complet: string
          poste: string
          role_codes: string[]
          role_names: string[]
        }[]
      }
      workspace_list_finance_users: {
        Args: Record<PropertyKey, never>
        Returns: {
          actif: boolean
          email: string
          id: string
          nom_complet: string
          poste: string
          relation_rh: string
          role_codes: string[]
          role_names: string[]
          salaire_base: number
        }[]
      }
      workspace_list_meeting_collaborators: {
        Args: Record<PropertyKey, never>
        Returns: {
          email: string
          id: string
          nom_complet: string
          photo_url: string
          poste: string
        }[]
      }
      workspace_list_roles: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          court: string
          nom: string
        }[]
      }
      workspace_list_teams_with_members: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          member_profile_ids: string[]
          nom: string
        }[]
      }
      workspace_redeem_external_meeting_invite: {
        Args: { p_token_hash: string }
        Returns: {
          ends_at: string
          invitee_name: string
          join_url: string
          meeting_id: string
          meeting_title: string
          provider_room_id: string
          starts_at: string
        }[]
      }
      workspace_task_has_participant: {
        Args: { p_profile_id: string; p_task_id: string }
        Returns: boolean
      }
      workspace_task_is_creator: {
        Args: { p_profile_id: string; p_task_id: string }
        Returns: boolean
      }
      workspace_transfer_document_ownership: {
        Args: { p_document_id: string; p_new_owner_profile_id: string }
        Returns: undefined
      }
      workspace_validate_commission: {
        Args: { p_commission_id: string }
        Returns: undefined
      }
      workspace_validate_external_meeting_turn_access: {
        Args: { p_meeting_id: string; p_token_hash: string }
        Returns: boolean
      }
      zone_assignment_expected_type: {
        Args: { _user_id: string }
        Returns: string
      }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
