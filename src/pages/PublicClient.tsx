import { useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import ClientForm from "@/components/forms/ClientForm";

const PublicClient = () => {
  const navigate = useNavigate();
  const { id: commercialPhone = "" } = useParams();
  const validCommercialPhone = /^\d{8,15}$/.test(commercialPhone) ? commercialPhone : "";
  const [submitted, setSubmitted] = useState(false);
  return (
    <main className="min-h-screen bg-muted/30 px-3 py-6 sm:px-6">
      <div className="mx-auto max-w-5xl">
        <Card className="mb-4">
          <CardHeader className="text-center">
            <img src="/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official" alt="AgriCapital" className="mx-auto h-16 w-auto" />
            <CardTitle>Demande de dossier client</CardTitle>
          </CardHeader>
          <CardContent>
            {submitted ? (
              <div className="space-y-3 py-8 text-center">
                <h2 className="text-lg font-semibold">Votre demande a été transmise</h2>
                <p className="text-sm text-muted-foreground">L’équipe AgriCapital vérifiera les informations avant la création définitive de votre dossier.</p>
                <button className="text-sm font-medium text-primary underline" onClick={() => navigate("/")}>Retour à l’accueil</button>
              </div>
            ) : (
              <ClientForm publicMode initialCommercialPhone={validCommercialPhone} client={undefined} onSuccess={() => setSubmitted(true)} onCancel={() => navigate("/")} />
            )}
          </CardContent>
        </Card>
      </div>
    </main>
  );
};
export default PublicClient;
