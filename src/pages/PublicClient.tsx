import { useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import ClientForm from "@/components/forms/ClientForm";

const PublicClient = () => {
  const navigate = useNavigate();
  const { id: commercialPhone = "" } = useParams();
  const validCommercialPhone = /^\\d{8,15}$/.test(commercialPhone) ? commercialPhone : "";
  const [submitted, setSubmitted] = useState(false);

  return (
    <main className="min-h-screen bg-muted/30 px-3 py-4 sm:px-6">
      <div className="mx-auto max-w-5xl">
        <header className="mb-4 flex justify-center">
          <img
            src="/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official"
            alt="AgriCapital"
            className="h-14 w-auto"
          />
        </header>
        {submitted ? (
          <div className="rounded-lg border bg-background px-4 py-10 text-center">
            <h2 className="text-lg font-semibold">Votre demande a été transmise</h2>
            <p className="mt-2 text-sm text-muted-foreground">
              L’équipe AgriCapital vérifiera les informations avant la création définitive de votre dossier.
            </p>
            <button className="mt-4 text-sm font-medium text-primary underline" onClick={() => navigate("/")}>
              Retour à l’accueil
            </button>
          </div>
        ) : (
          <ClientForm
            publicMode
            initialCommercialPhone={validCommercialPhone}
            client={undefined}
            onSuccess={() => setSubmitted(true)}
            onCancel={() => navigate("/")}
          />
        )}
      </div>
    </main>
  );
};

export default PublicClient;
